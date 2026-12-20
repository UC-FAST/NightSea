# NightSea 上帝对象审计

> 扫描范围：`entry/src/main/ets` 下 347 个 `.ets/.ts` 文件，共约 70,839 行。
> 判定维度：对象跨度行数、方法数、字段数、import 数、职责域跨度、跨层依赖。
> 方法/字段数为静态近似统计（成员层缩进 + 签名匹配，跨行签名计 1 次）；行号基于当前工作区。

> 命名更新（2026-12-20 全代码库命名清理）：本文以下为历史审计记录，部分文件/类名已重命名（例如 `service/CacheService.ets`→`service/LibraryStorageService.ets`、`service/webdav/WebDavImportController.ets`→`service/nas/NasImportController.ets`、`CloudSyncService`→`CloudTableSyncService`、`WebDavOnlineMetadataController`→`NasOnlineMetadataController`；完整旧→新映射与保留值见 `docs/naming-compatibility.md`）。行号基于审计时工作区，可能已漂移。

## 2026-12 更新（质量收口后实测）

> 行数按 node `split(/\r?\n/).length` 实测（2026-12-15）。以下「原规模」取自本文件历史审计；下文各节保留为历史记录。

已完成拆分：

| 对象 | 当前行数 | 原行数 | 去向 |
|---|---:|---:|---|
| `pages/Index.ets` | 1196 | 4202 | `pages/index/` 控制器与 `IndexAssembly` |
| `service/AudioService.ets` | 1164 | 2194 | `service/audio/`（桌面歌词、投播、会话绑定、规则） |
| `viewmodel/PlayerViewModel.ets` | 2640 | 2792 | pass 1 偏好/统计调度/自动同步/歌词信号；pass 2a 在线播放/分享；pass 2b `CloudUiBridgeController` / `PlaybackProgressController` |
| `service/webdav/WebDavImportController.ets` | 449 | 1113 | `service/webdav/` 连接/浏览/下载子控制器 |
| `service/CacheService.ets` | 465 | 885 | 窄接口 `service/cache/*Access` |
| `viewmodel/controllers/LyricsController.ets` | 461 | 976 | 在线/云/时间轴/本地文件子控制器 |
| `viewmodel/controllers/CloudLibraryController.ets` | 1009 | 1506 | 徽标快照/对账/歌单合并/接续加载/规则 |
| `viewmodel/controllers/CloudAudioController.ets` | 804 | 971 | `CloudTransferGate` / `CloudUploadJournal` / 规则 |
| `viewmodel/controllers/MusicFolderSyncController.ets` | 953 | 943 | `syncOneMusicFolder` 拆步骤 + `FolderSyncRun`/侧车歌词/规则 |
| `pages/LyricsPage.ets` | 858 | 857 | 未拆（单域展示 UI） |

仍偏大（后续候选）：

- `PlayerViewModel.ets` 2640 行：核心播放状态机与跨控制器编排，继续拆需保持 67 条 `@Trace/@Computed/@Monitor` 声明行与 public 成员不变。
- `CloudSyncService.ets` 1565 行：逐表 API 已下沉 `service/cloud/CloudTableApi.ets`，仍含调度/看门狗/表注册；`IndexAssembly.ets` 1189 行（页面装配与全部 Host 工厂）；`CloudLibraryController.ets` 1009 行、`MusicFolderSyncController.ets` 953 行、`LyricsPage.ets` 858 行、`CloudAudioController.ets` 804 行。
- 超宽接口已按领域分组（仅命名/组合拆分，调用点未变）：`LibraryPageViewHost`（39 成员）→ `LibraryTabHost` / `LibraryDetailHost` / `LibrarySelectionHost` / `LibraryActionHost`；`ImportHost`（27 成员）→ `ImportUiHost` / `ImportProgressHost` / `ImportLibraryHost`。
- 质量门禁：全量 lint error 由 7 清零（全部 `await-thenable`）；`scripts/check-encoding.mjs` 纳入 `scripts/gate.ps1`；gate 增加 `check lint --incremental`。

## 结论速览

| 级别 | 对象 | 位置 | 规模 | 主要问题 |
|---|---|---|---|---|
| 高 | `struct Index` | `pages/Index.ets:122-4202` | 4202 行 / 253 方法 / 89 字段 / 72 import | 页面 UI、业务流程编排、Host 适配与弹层路由全部集中在一个 struct |
| 高 | `PlayerViewModel` | `viewmodel/PlayerViewModel.ets:126-2792` | 2792 行 / 138 方法 / 119 字段 / 67 个 `@Trace` / 64 import | 拆出 16 个 Controller 后本体仍持有大量跨域状态与行为，并用约 350 行 HostContext 接线 |
| 高 | `AudioService` | `service/AudioService.ets:63-2194` | 2194 行 / 90 方法 / 63 字段 | AVPlayer 生命周期 + 音频焦点混音 + AVSession/卡片 + 桌面歌词 + 投播状态机 |
| 中 | `CloudSyncService` | `service/CloudSyncService.ets:106-1720` | 1721 行 / 约 100 方法 / 53 字段 | 配置开关、账号恢复、同步调度/重试/看门狗、表注册、逐表读写 API、进度发布混在一起 |
| 中 | `CloudLibraryController` | `viewmodel/controllers/CloudLibraryController.ets:91-1506` | 1506 行 / 56 方法 / 23 字段 / 注入 9 个控制器 | 云徽标、账号生命周期、上传、拉取/强同步、删除对账、接续候选查询混合 |
| 中 | `WebDavImportController` | `service/webdav/WebDavImportController.ets:73-1113` | 1113 行 / 53 方法 / 52 字段 | UI 状态机 + 连接/密码/登录框 + 路径浏览 + 下载队列导入 + 云连接同步 + 流地址解析 |
| 中 | `CacheService` | `service/CacheService.ets:53-885` | 885 行 / 108 方法 / 20 字段 / 32 import | 门面型超宽接口：偏好、歌曲、歌单、统计、屏蔽、歌词、封面、云音频、导入、UUID 全在一个类 |
| 中 | `LyricsController` | `viewmodel/controllers/LyricsController.ets:51-976` | 976 行 / 46 方法 / 13 字段 | 本地缓存/标记 + 多源在线检索 + 云歌词合并 + 本地 `.lrc`/偏移 + 解析/时间轴/播控输出 |
| 中 | `CloudAudioController` | `viewmodel/controllers/CloudAudioController.ets:79-971` | 971 行 / 29 个长方法 | 传输进度/后台任务/通知、Wi-Fi 与存储门控、上传下载删除、待上传恢复/孤儿清理混合 |
| 低 | `MusicFolderSyncController` | `viewmodel/controllers/MusicFolderSyncController.ets:95-943` | 943 行 / 19 方法 | 整体内聚，但单方法 `syncOneMusicFolder` 约 410 行；侧车歌词与 Toast 略偏域 |
| 低 | `NightSeaDatabase` | `service/NightSeaDatabase.ets:59-863` | 864 行 / 24 方法 | 单域（建库/迁移/表重建），体量来自历史迁移累积 |
| 低 | `LyricsPage` | `pages/LyricsPage.ets:62-857` | 857 行 / 45 方法 / 37 字段 | 内聚的歌词展示 UI，无网络/持久化/业务控制器逻辑 |

## 一级（严重，典型上帝对象）

### 1. `struct Index` — `entry/src/main/ets/pages/Index.ets:122-4202`

规模：文件 4202 行，`struct Index` 4081 行，253 个方法，89 个字段，72 条 import（72 个模块）；`@Local` 30 个；内部 12 个 `build*` 工厂（其中 11 个 Host/选择动作工厂），19 个 Host/Controller 成员。

职责域：
- 初始化/窗口尺寸/安全区/分屏双列；Tabs 顺序、NAS 标签显隐与自动进入（`normalizeSideBySidePage`、`handleNasTabsVisibilityChanged`、`leaveNasForHiddenTabs`、`reorderLibraryTabs`）。
- 搜索/来源筛选/排序及持久化（`toggleSearch`、`selectSource`、`toggleGroupSort`、`applyPlaylistSort`、`LibrarySortStorage` 调用）。
- 字母索引、可见范围、滚动位置恢复（`indexLetters`、`onRootVisibleRange`、`scrollToFlatIndex`、`rootGridLayoutVersion`）。
- 管理模式/选择动作/全部行操作（`enterManageFromGroup`、`exitManage`、`downloadNasSong`、`downloadNasEntries`、`deleteNasConnections` 等）。
- 定位当前歌曲与详情跳转（`locateCurrentSong`、`locateInPlaylists`、`locateScrollTo`、`scrollDetailToSong`、`locateScrollToken`）。
- 半模态会话、选歌面板、设置面板、Toast（`sheet`、`picker`、`sheetPresenter`、`settingsController`）。
- 根层共享封面/转场/布局（`RootOverlayView` 相关、`buildRootHost` 等）。
- 大量 `@Builder` UI 渲染方法。

结论：页面同时是 UI、流程编排层、Host 适配层与数据入口，是最典型的上帝对象。

拆分方向（建议）：
- 按流程域抽出控制器/presenter：搜索与排序、选择与管理操作、定位与滚动恢复、Tabs/NAS 显隐、面板/弹层路由；`Index` 只保留状态绑定、生命周期事件与构建。
- 将 11 个 `build*Host` 工厂迁到各控制器自身或独立装配文件。

### 2. `PlayerViewModel` — `entry/src/main/ets/viewmodel/PlayerViewModel.ets:126-2792`

规模：文件 2792 行，类跨度 2667 行，138 个方法，119 个字段（近似），67 个 `@Trace`，64 条 import；持有 16 个 Controller 成员、2 个 Host 对象（`hostContext`、`hosts`）、3 个 Service 成员（`audio`、`cache`、`lyricsService`）。

职责域与证据：
- 初始化/生命周期/全局接线：`init`（L852-1049）完成通知/后台任务/账号/云同步初始化、曲库与歌单加载、三类云监听、缓存变更监听、恢复排序/设置/播放进度、延迟封面修复；`onLocaleChanged`、`onBackground`、`onForeground`、`release`。
- 曲库/歌单/屏蔽/收藏状态与行为：`songs`、`playlists`、`blockedIds`、`isFavorite`、`toggleFavorite`、`visibleSongs`、`isCloudSongsHidden`、`playlistSongs`、`playPlaylistSong`。
- 队列/播放状态机/进度：`queue`、`toggle`、`resume`、`pause`、`playIndex`、`next`、`previous`、`seekTo`、`seekToLyricLine`、`handleTime`、`handleDuration`、`handleCompleted`、`handlePlayError`、`setPlayMode`、`setPlaybackSpeed`、`saveProgress`。
- 播放统计：`loadPlayStats`、`mergeCloudPlayCounts`、`recordPlay`、`markRecentPlay`、`applyStatsSortIfNeeded`、`finalizePlayCount`、`accumulatePlayTime`、`playCount`，模块级 `PLAYER_CACHE_STATE`。
- NAS/WebDAV 在线播放（直接实现）：`playNasOnline`、`isOnlinePlayback`、`saveOnlineCover`、`notifyOnlineCoverChanged`、`startOnlineTarget`、`playOnlineIndex`、`nextOnline`、`previousOnline`、`leaveOnlineMode`，状态 `onlineSong`、`onlineQueue`、`onlineSessionToken`。
- 云同步/云 UI 状态：订阅 `cloudSyncService`、`cloudAccountLoggedIn`、`downloadCloudOnlySong`、`handleCloudSyncDisabled`、`cloud*` 一批 `@Trace`、`nasConnectionsSeq`。
- 歌词/封面/文件夹同步/设置：`lyrics` 与歌词状态；`covers`/`cloudCovers`/`coverVersion`/`clearCache`；`musicFolders` 状态与自动同步调度/节流（L2493-2560、L2637-2681）；`setVolumeBalance*`、桌面歌词（L2456-2584）、`setPlayWithOtherApps`、`shareSong`/`saveSongAs`。
- 其它：桌面卡片命令 `handleCardCommand`/`flushCardCommands`；接续 `createContinuationSnapshot`/`pauseForContinuation`/`applyContinuation`。

`@Trace` 状态大致 7 类：曲库/歌单/播放/队列/排序/屏蔽（19）、设置/响度/桌面歌词/混音（10）、封面版本（1）、歌词/外部歌词/云歌词来源（13）、文件夹同步（11）、云端 UI/NAS（10）、其它（3）。

拆分方向：继续抽出「在线播放」「文件夹自动同步调度」「设置与播放偏好持久化」「统计排序包装」「歌词 UI 信号」「云 UI 桥接」「外部 `.lrc` 队列」「卡片命令」；VM 只保留核心播放状态机、队列协调与跨控制器事件。

### 3. `AudioService` — `entry/src/main/ets/service/AudioService.ets:63-2194`

规模：文件 2194 行，类跨度 2132 行，90 个方法，63 个字段，20 条 import。

职责域与证据：
- 播放器生命周期/在线播放：`init`、`initSession`、`load`、`loadOnline`、`play`/`pause`/`toggle`/`stop`/`seek`、`bindEvents`、`destroyPlayer`、`release`（token 防旧回调）。
- 音频焦点/混音策略：`handleAudioInterrupt`、`setPlayWithOtherApps`、`requestAudioSessionUpdate`、`applyPlayWithOtherAppsSession`、`retryMixSessionActivation`、`restoreDefaultAudioSession`、`releaseIdleAudioSession`、`bindAudioSessionCallback`、`cleanupAudioSessionOnRelease`。
- AVSession/元数据/卡片/歌词行同步：`initSession`、`updateSessionPosition`、`updateSessionState`、`syncState`、`refreshMetadata`、`setDisplaySong`、`setFavoriteState`、`setLyrics`、`updateLyricLine`、`scheduleCardLyricSync`、`resetCardLyric`、`syncFormCard`。
- 系统桌面歌词（约 330 行、20+ 方法）：`isDesktopLyricSupported`、`setAppForeground`、`setDesktopLyricEnabled`、`applyDesktopLyricEnabled`、`hideDesktopLyricForDisable`、`desktopLyricShowable`、`syncDesktopLyricVisibility`、`requestDesktopLyricVisibility`、`bindDesktopLyricController`、`onDesktopLyricEnabledFromSystem`、`onDesktopLyricVisibilityChanged`。
- 投播状态机：`openCastPicker`、`installOutputDeviceWatcher`、`handleOutputDeviceChanged`、`beginCast`、`switchCastDevice`、`endCast`、`handleCastFailure`、`applyCastSettings`、`applyCastSeek`、`handleCastPlaybackState`、`handleCastSeekDone`、`syncCastState`、`releaseAudioSessionForCast`。
- 已委托：响度 `AudioLoudnessController`；后台任务 `backgroundTaskCoordinator`；元数据写入 `AudioMetadataWriter`；投播底层 `AudioCastController`（但状态机仍在 AudioService）。
- 不负责：播放队列控制（仅转发 AVSession/投播的 next/previous 回调给 VM）。

拆分方向：抽出 `DesktopLyricController`、`CastSessionController`（投播字段/队列/状态机）、`PlaybackSessionBinder`（AVSession + 卡片 + 元数据 + 歌词行推送）；`AudioService` 只保留 AVPlayer/在线源/焦点会话/后台任务与对外回调。

## 二级（中等，多职责对象）

### 4. `CloudSyncService` — `entry/src/main/ets/service/CloudSyncService.ets:106-1720`

规模：1721 行 / 约 100 方法 / 53 字段 / 35 import。表级逻辑已大量下沉 `service/cloud/*`，但本类仍横跨多个域：
- 配置/开关/缓存状态：`init`、`initialize`、`loadCachedState`、`applyCachedState`、`markCloudSyncEnabled`、`setCloudSyncEnabled`、`applyCloudSyncEnabled`、`setAudioWifiOnlyEnabled`、`setAutoUploadImportedEnabled`、`publishSyncActive`。
- 账号关联：`bindSyncAccount`、`pauseForLogout`、`restoreAfterLogin`、`restoreSyncAfterLoginIfNeeded`。
- 调度/并发合并/重试/看门狗：`syncNow`、`syncNowAndWait`、`syncTablesNowAndWait`、`syncSongFilesNow`、`scheduleSync`、`mergePendingSync`、`waitForSyncIdle`、`syncTableBatch`、`runCloudSync`、`startSyncWatchdog`、`recoverIfStalled`、`abortStaleSync`、`cloudChangeWatcher`。
- 表注册：`ensurePlaylistSetup`、`registerCloudTables`、`ensurePlaylistMemberTable`、`ensureCoverTable`、`ensureBlockedStateTable`、`ensureSongFileTable`、`ensureLyricTable`。
- 逐表读写/强制上传/查询 API：`upsertPlaylists`、`forceUploadPlaylists`、`forceUploadPlaylistMembers`、`forceUploadSongMeta`、`deleteSongFiles`、`tombstoneSongMetaRows`、`uploadSongFilesNow`、`uploadCoverFilesNow`、`upsertSongLyric(s)`、`deleteSongLyricRows`、`query*`、`queuePlaylistDelete`、`flushPendingPlaylistDeletes`。
- 进度/状态发布：`handleProgress`、`getSnapshot`、`notifySyncListener`、`notifyStatusListener`。
- 网络/Wi-Fi：本类只持久化开关，真正门控在 `CloudAudioController.canTransferCloudAudio`。

拆分方向：把逐表查询/写入/强制上传 API 归并回各 store 或独立门面；保留配置/开关/账号恢复/调度/重试看门狗/进度/表注册等编排职责。

### 5. `CloudLibraryController` — `entry/src/main/ets/viewmodel/controllers/CloudLibraryController.ets:91-1506`

规模：1506 行 / 56 方法 / 23 字段，构造注入 9 个控制器。职责：
- 云徽标/状态快照：`badge`/`copyBadge`/`patchBadge`/`touchBadge`、`cloudSyncBadgeState`、`nasConnectionCloudBadgeState`、`playlistCloudState`、`markNasConnectionsPending`、`markCloudUploading`、`refreshCloudFileStatusFromDb`、`refreshCloudFileKeys`、`refreshCloudAudioUsage`。
- 账号生命周期/重置：`onAccountLoggedIn`、`resetLocalStateForAccountSwitch`、`onAccountLoggedOut`、`purgeCloudOnlySongsForLogout`、`onCloudSyncDisabled`。
- 上传：`pushSongMeta`、`pushSongMetaAsync`、`buildSongMetaRows`、`pushPlaylistToCloud`、`removePlaylistFromCloud`、`pushLocalPlaylistsBeforeSync`、`prepareLocalPlaylistsForSync`。
- 拉取/强同步：`refreshLibraryFromCloudForPull`、`runPullRefresh`、`refreshLibraryFromCloudOnForeground`、`pullCloudAudioFromCloud`、`refreshCloudAudioManagement`、`refreshPlaylistsNow`、`pullPlaylistsFromCloud`、`reloadPlaylistsFromCloud`。
- 合并/对账：`reloadCloudLibrary`、`reloadAfterCloudSync`、`reconcileDeletedSongsFromCloud`、`reconcileCloudAudioEntriesFromCloud`、`applyCloudPlaylistMerge`、`onCloudSyncSucceeded`。
- 接续：`loadContinuationCandidates`、`ensureContinuationSongEntry`。

拆分方向：拆出徽标快照、云端删除/音频对账、歌单云合并、接续候选查询；保留账号事件、拉取/强同步与同步后重载编排。

### 6. `WebDavImportController` — `entry/src/main/ets/service/webdav/WebDavImportController.ets:73-1113`

规模：1113 行 / 53 方法 / 52 字段。职责：
- UI 状态机：`@Trace view`/`phase`、连接/条目/路径/错误/进度/排队/导入状态、`open`、`ensureOpen`、`refreshConnections`、`handleBack`、`closeBrowse`、`startAdd`、`startEdit`、`resetBrowsing`。
- 连接 CRUD/密码/认证：`passwordStatusFor`、`refreshPasswordStatuses`、`showAuthPrompt`、`cancelAuthPrompt`、`submitAuthPrompt`、`saveConnection`、`testConnection`、`deleteConnection`。
- 浏览会话：`connectAndBrowse`、`enter`、`goParent`、`refreshCurrentPath`、`loadPath`、`pathStack`、`activeClient`。
- 下载队列/导入/临时文件/后台任务：`downloadAndImport`、`downloadEntries`、`enqueueDownloads`、`prependQueuedEntries`、`takeQueuedEntries`、`clearDownloadQueue`、`runDownloadQueue`、`cancelDownload`、`deleteTempFiles`、`releaseBackground`。
- 完成态/进度查询：`markCompleted`、`isConnectionDownloading`、`isSongCompleted`、`isSongImporting`、`isSongQueued`、`downloadProgressForSong`。
- 云连接同步回调与流地址：`pullFromCloud`、`forceUploadConnections`、`resolveStreamSource`（含自签名 TLS 判断）。
- 错误/Toast：`setError`、`handleError`、`showErrorToast` 及多处 `host.showToast`。
- 在线元数据/歌词/封面搜索不在本类（位于 `WebDavOnlineMetadataController`）。

拆分方向：拆为连接/密钥/登录框控制器、路径浏览控制器、下载导入队列控制器；流地址解析归入连接仓库或独立服务。

### 7. `CacheService` — `entry/src/main/ets/service/CacheService.ets:53-885`

规模：885 行 / **108 方法** / 20 字段 / 32 import；`implements CoverAccess, PreferenceAccess`，本质是 13 个子 store/repo 的组合门面（`prefsStore`、`songRepo`、`playlistRepo`、`cloudAudioStore`、`audioImportStore`、`statsRepo`、`blockedRepo`、`lyricsStore`、`coverMetadataStore`、`coverCacheStore`、`coverFileStore` 等）。方法分类：
- 初始化/迁移/加载状态（约 15）：`init`、`initRdbAndMigrate`、`migrateLegacyData`、`getLoadStatus`、`flush`/`flushSync`。
- 通用 Preferences（6）：`getString/getNumber/getBoolean`、`putString/putNumber/putBoolean`。
- 歌曲/歌单/统计/屏蔽（约 28）：如 `loadSongs`/`saveSongs`、`updateSongCoverPaths/TrackNumbers/Loudness`、`loadPlaylists`/`savePlaylists`、`upsertPlaylistMemberships`、播放统计、屏蔽列表、`deleteSong`。
- 歌词缓存（约 23）：`loadLyrics`/`saveLyrics`/`saveLyricsFromCloud`、更新时间与清除标记、来源与偏好、容量/清空。
- 封面（约 20）：内存 PixelMap 缓存 `getCachedCover`/`getCachedCoverHit`/`acquireCover`/`releaseCover`/`loadCover`/`peekDefaultArtwork`、落盘/云封面/内嵌封面、来源元数据、清理。
- 云音频文件（6）、导入与刷新（5）、UUID/工具（4）。
- 不涉及通知/流式缓存。

拆分方向：保留 `CacheService` 作为组合根与跨域协调（`clearAll`/`deleteSong`）；对外按领域提供窄接口（SongLibraryStore、PlaylistStore、LyricsCacheAccess、CoverCacheAccess、CloudAudioFileStore、AudioImportService），UUID 等工具移出。

### 8. `LyricsController` — `entry/src/main/ets/viewmodel/controllers/LyricsController.ets:51-976`

规模：976 行 / 46 方法 / 13 字段。围绕歌词生命周期但横跨多个子域：
- 本地缓存/状态：`cachedLyrics`、`hasLyrics`、`rememberLyrics`、`isLyricsMissed`、`isLyricsUserCleared`、`refreshLyrics`、`clearLyricsForSong`、`loadLyricsFromCache`、`resetState`。
- 在线多源检索/内存会话：`searchLyricsFromSource`、`searchOnlineLyricsSource`、`searchLyricsForSong`、`onlineLyrics: OnlineLyricsMemory`、`onlineLyricsSource`。
- 本地 `.lrc` 选择与偏移：`pickLocalLyrics`、`applyLyricsFromUri`、`readLyricsOffset`、`setLyricsOffset`。
- 云歌词合并/回填/拉取写入：`onCloudSyncCompleted`、`pullCloudLyricsFromCloud`、`runCloudLyricsMerge`、`loadLyricsFromCloud`、`saveLyricsToCloud`、`pullCloudLyrics`。
- 解析/时间轴/播控输出：`applyLyrics`、`retimeForDuration`、`syncLineIndex`、`selectLine`、`buildStandardLrc`、`currentLyricText`、`nextLyricText`，调用 `audio.setLyrics`/`updateLyricLine`。

拆分方向：`LyricsOnlineSearch`、`LyricsCloudSyncBridge`、`LyricsTimelinePresenter` 与本地 `.lrc` 操作分离，保留缓存与加载编排。

### 9. `CloudAudioController` — `entry/src/main/ets/viewmodel/controllers/CloudAudioController.ets:79-971`

规模：971 行 / 29 个偏长方法。职责：
- 传输进度/后台任务/通知：`beginTransfer`、`updateTransfer`、`endTransfer`、`isBusy`、`isDownloading`。
- 偏好/账号状态：`setAudioWifiOnlyEnabled`、`setAutoUploadImportedEnabled`、`resetAccountState`。
- 上传/下载/删除/用量/条目查询：`autoUploadImportedSongs`、`downloadCloudAudioForSongs`、`uploadSongsToCloud`（L240-389 长方法）、`removeCloudAudioForSongs`、`getCloudAudioUsage`、`getCloudAudioEntries`、`ensureCloudSongDownloaded`。
- 网络/空间门控：`canTransferCloudAudio`（`NetworkState.isWifi`）、`ensureCloudSongDownloadedDetailed`、`performCloudDownload`（`StorageSpace`）。
- 上传恢复/回滚/孤儿清理：`savePendingUploads`、`clearPendingUploads`、`rollbackNewUploads`、`recoverPendingUploads`、`reconcileOrphanArtifacts`。
- 云音频行构建/清理/响度标签/源激活：`buildSongFileRows`、`removeCloudAudioByKeys`、`applyCloudAudioRemoval`、`LoudnessTagService`、`SongSourceService`。

拆分方向：抽 `CloudTransferGate`（网络/空间/配额）与 `CloudUploadJournal`（pending/rollback/recover/orphan），控制器只保留上传/下载/删除主流程。

## 三级（体量大但内聚，非优先）

- `MusicFolderSyncController`（`viewmodel/controllers/MusicFolderSyncController.ets:95-943`，943 行 / 19 方法）：整体围绕「扫描→导入/更新/移动→删除确认→提示」，内聚度尚可；明显问题是 `syncOneMusicFolder`（L467-876，约 410 行）过长，以及侧车歌词导入/云推送与 Toast 结果展示略偏域。可先拆私有步骤方法与侧车歌词模块。
- `NightSeaDatabase`（`service/NightSeaDatabase.ets:59-863`，864 行 / 24 方法）：只负责打开数据库、版本迁移、表重建/行复制校验，无业务 CRUD；历史迁移累积导致体量大，可按版本拆 migration 单元。
- `LyricsPage`（`pages/LyricsPage.ets:62-857`，857 行 / 45 方法 / 37 字段）：纯歌词展示 UI（渲染、滚动跟随/锁定、布局度量、点击行 seek、收藏、菜单事件外抛），无网络/持久化/控制器逻辑；如继续膨胀可抽滚动跟随状态机与度量 helper。

## 其余大文件（参考，不属于上帝对象）

- `LyricsService` 527、`CoverCacheStore` 540、`CoverFileStore` 521、`LyricsCacheStore` 531、`CloudSyncConfigStore` 557、`FormCardService` 661、`WebDavOnlineMetadataController` 535、`SettingsSheets` 624、`SheetHostView` 631（struct 599 行）等均为单域/就近内聚实现。
- 导出对象跨度 > 600 行的共 11 个（外加 `struct Index`）：`PlayerViewModel`、`AudioService`、`CloudSyncService`、`CloudLibraryController`、`WebDavImportController`、`LyricsController`、`CloudAudioController`、`MusicFolderSyncController`、`CacheService`、`NightSeaDatabase`、`LyricsPage`。

## 建议拆分顺序

1. `Index`：收益最大、边界最乱；按流程域拆控制器/presenter，页面只留构建与事件。
2. `AudioService`：桌面歌词、投播状态机边界清晰，最适合先抽。
3. `PlayerViewModel`：继续抽在线播放、统计排序、文件夹自动同步调度、设置、歌词 UI 信号、云 UI 桥接。
4. 其余二级对象按实际改动痛点逐个收窄接口/拆子模块（`CacheService` 窄接口化、`WebDavImportController` 拆连接/浏览/下载、`CloudSyncService` 下沉表 API、`CloudLibraryController` 拆对账与徽标、`LyricsController` 拆在线/云/时间轴、`CloudAudioController` 拆门控与日志）。

## 给执行 AI 的约束（建议）

- 先读 `AI守则.md`、`.ai/lessons.md`、`.ai/state.md` 与 `refactor/ARCHITECTURE-RULES.md`（V2 状态规则：`@Trace`/`@Computed`/`@Monitor`/`@Param`+`@Event` 约束、失效层规则）。
- 一次只重构一个对象的一个子域，保持外部行为、界面与既有交互语义不变；每步单独可回退。
- 纯逻辑抽成纯函数/纯类并补 hypium 单测；遵循 ArkTS 严格模式（无 `any`/`unknown`/`as`/动态属性，不混用 V1/V2）。
- 不修改数据库 schema、权限、资源语义；不碰 `build/`、`.hvigor/`、`oh_modules/`、签名与 SDK 配置；不顺手重构无关文件。
- 自动验证：`devecocli build`、`devecocli check lint --incremental`、`hvigorw` 单测、工程门禁脚本（V1/V2、失效层、静默 catch）；涉及 UI 的自动测试或点击操作先向用户确认。
- 交付时给出：改动清单（路径:行）、自动验证结果、行为不变的说明、最多 5 条待人工验收项。
