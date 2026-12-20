# 命名兼容与迁移说明（Naming Compatibility）

本文档记录 NightSea 命名清理中**不随代码标识一起改名的持久化 / 跨设备 / 外部契约**，以及已完成的旧代码名 → 新代码名映射和后续可选迁移事项。后续若确需修改下列保留值，必须按本文档评估迁移与双读兼容。

## 1. 命名约定

- **跨协议 NAS 抽象统一使用 `Nas*` 词根**：连接、条目、错误、流源、客户端、仓储/存储、导入/下载/上传、在线元数据、接续等跨 WebDAV/SMB/DLNA 的代码使用 `Nas*`（如 `NasConnection`、`NasOnlineMetadataController`、`NasImportController`、`NasPlaybackController`）。
- **仅真正 WebDAV 协议逻辑保留 `WebDav*`**：`WebDavXml`、`WebDavDiscoveryRules`/`WebDavDiscoveryService`、`WebDavRcpPut`、`WebDavRedirectRules`、`WebDavRemoteCleanup`、`WebDavUploadCleanupRules`、`WebDavMoveRetryRules`、`buildWebDavUrl`/`buildWebDavBaseUrl`/`hrefToRemotePath`、`DEFAULT_WEBDAV_*`/`defaultWebDavPort`、`PROTOCOL_WEBDAV` 等。
- **NAS 网络流播放统一使用 `NasPlayback*`**（替换原 `OnlinePlayback*`）；`Song` 内存字段使用 `nasOnly`（跨设备快照字段 `ContinuationSnapshot.onlineOnly` 保留旧名，见下）。互联网歌词/封面服务使用 `OnlineLyricsService`/`OnlineCoverService`/`LyricsOnlineSearch` 等词根，“在线”不再混用于 NAS 流播放。
- **服务/控制器按职责命名**：文件任务通知 `ImportSyncNotificationService`、歌曲技术信息 `SongFileInfoService`、另存为 `SongExportService`、导入器 `AudioImporter`、本地持久化 `LibraryStorageService`、云表同步 `CloudTableSyncService`、响度/标签读取 `AudioTagService`、播控元数据 `AvSessionMetadataWriter` 等。
- **不再使用的旧名**（除了下述保留字面量/白名单外）不得再出现在 `entry/src/main/ets` 与 `entry/src/test` 的新增代码中。

## 2. 必须保留的持久化 / 跨设备 / 外部标识

> 原则：**只改名代码符号、文件/目录、注释与日志标签**；下列值保持原样。若未来要改，需要数据迁移或双向兼容。

### 2.1 数据库与云同步

- 数据库文件名 `nightsea.db`；`schema_meta` 版本号（当前 9）。
- 表名：`songs`、`library_playlists`、`play_stats`、`blocked_states`、`blocked_ids`、`songmeta`、`songfiles`、`songcovers`、`songlyrics`、`playlistmembers`、`blockedstates`、`nasconnections`、`playlists`、`playlists_migrate` 等。
- 所有表列名与列值（含 `nasconnections` 的 `id/name/protocol/host/port/rootPath/username/useTls/allowSelfSigned/hasPassword/protocolConfig/deleted/password` 预留列，及 `SongRowCodec`/`SongFileRow`/`CoverFileRow` 等列名）。
- 云同步表映射、签名版本（`v9`/`v1`）、`naturalbase_rdb_aux_<table>_log` 等系统同步表名。

### 2.2 Preferences / 存储 / AssetStore

- 偏好文件名：`music_player`、`cloud_sync`、`cloud_sync_intent`、`account`。
- 全部 Preferences key（含历史迁移 key）：`songs`、`playlists`、`playStats`、`blockedStates`、`blockedIds`、`libraryRdbMigrated`、`coverIndex`、`coverMisses`、`lyricsIndex`、`lyricsMisses`、`lyricsUserCleared`、`lyricsClearedAt`、`lyricsSourcePrefs`、`sortMode`、`sortAsc`、`sortNewestFirstMigrated`、`volumeBalance`、`volumeBalanceTarget`、`desktopLyricEnabled`、`lyricsTranslationEnabled`、`lyricsRomajiEnabled`、`playWithOtherApps`、`playbackSpeed`、`playMode`、`lastSongId`、`lastPosition`、`playStatsKeyedBySongKey`、`playlistIdScheme`、`playlistCloudMigratedV2`、`playlistTableVersion`、`folderUri`、`folderUris`、`autoSyncFolderKeys`、`coverIntegrityVersion`、`cloudPendingUpload`、`cloudOrphanCleanupDoneV1`、`notificationPromptSuppressed`、`gripMode`、`gripHoldingSide`、`locateButtonX`、`locateButtonY`、`listRowsLayout`、`libraryTabOrder`、`librarySourceFilter`、`libraryPlaylistSortMode`、`libraryGroupSortAsc:<mode>`、`libraryDetailSortMode:<mode>`、`libraryDetailSortAsc:<mode>`、`lastSyncAt`、`lastPlaylistSyncAt`、`songMetaOwnedKeys`、`audioWifiOnlyEnabled`、`autoUploadImportedEnabled`、`cloudSyncEnabled`、`resumeSyncOnLogin`、`syncAccountId`、`pendingPlaylistDeletes`、`stateAudit` 等。
- 本地目录名：`distributedFilesDir/music`、`filesDir/cloud_library`、`cacheDir/cloud_audio`、`filesDir/covers`、`filesDir/lyrics`、`filesDir/share`、`cloudFileDir/audio`、`cloudFileDir/covers`。
- AssetStore 密码别名前缀：`nightsea.webdav.`（`NasSecretStore.ALIAS_PREFIX` 保持该字面量；旧连接密码仍能读取）。
- 运行期缓存目录名：`cacheDir/webdav`、`cacheDir/webdav-tab`（本轮不改，避免旧缓存残留；后续如改需清理旧目录）。
- 封面/默认图/Widget 文件：`default_cover_v2.png`（兼容清理 `default_cover_v1.png`）、`default_v3`、`default_cover_v2`、`form-card-ids.json`、`form-card-types.json`、`form-card-state.json`、`form-card-backdrop-` 前缀。

### 2.3 逻辑来源、去重与协议值

- 逻辑来源前缀 `webdav://`（`Song.sourcePath`/`Song.sourceFolder`/`ImportSource` 及 `NasDedup` 解析）：字面量保持 `webdav://`，即使代码名已改为 `Nas*`。
- 稳定远端去重键格式：分隔符 `\u0000`；WebDAV `http|https \0 host \0 port \0 username \0 rootPath \0 remotePath`；SMB `smb \0 host \0 port \0 username ...`；DLNA `dlna://<udn>`。不得改变分隔符/字段顺序。
- 协议值：`webdav`、`smb`、`dlna`、`deleted`（`nasconnections.protocol`、`ContinuationSnapshot.remoteProtocol`、云端同步行）。
- `Song.id` 格式 `nas:<connectionId>:<remotePath>`；`SongKey`/云 `songKey` 格式；`cloud://` 占位前缀；内容指纹 `v1:<size>:<sha256>`。
- 其他存储值：`SONG_DELETED_MARKER = '__nightsea_deleted__'`、`meta:` 元数据键前缀、歌单/列表分隔兼容字符 `\u001f`。
- 来源分类字符串：封面/歌词来源 `netease`、`qq`、`itunes`、`lrclib`、`album`、`local`、`api`、`cloud`、`embedded`；响度来源 `REPLAYGAIN_TRACK_GAIN`、`REPLAYGAIN_ALBUM_GAIN`、`R128_*`、`MEASURED-V2`、旧 `MEASURED` 等。
- `SongSortMode` 数值（`TITLE=1`、`ADDED_AT=5`、`RECENT=6`、`PLAY_COUNT=7`、`TRACK_NO=8`、`REMOTE_ORDER=9`）。

### 2.4 跨设备 / 系统外部契约

- 应用接续 Want 参数键：`nightsea.extra.param.continueSnapshot`、`SUPPORT_CONTINUE_SOURCE_EXIT_KEY=false`；日志中的 `continue snapshot...` 字段仅日志。
- `ContinuationSnapshot` JSON 字段名全部保持不变（尤其 `onlineOnly`、`remoteConnectionId`、`remoteProtocol`、`remoteHost`、`remotePort`、`remoteRootPath`、`remoteUsername`、`remoteUseTls`、`remoteUdn`、`schemaVersion=1`）；即使 `Song` 内存字段已改 `nasOnly`，序列化字段仍为 `onlineOnly`。
- 卡片 RPC 命令：`cardPrevious`、`cardToggle`、`cardNext`、`cardFavorite`、`cardToggleDesktopLyric`、`cardCycleLoop`。
- 通知 ID：导入/同步 `1001`、云传输 `2001`、NAS 上传 `3001`、NAS 下载 `3002`。
- LRC 打开类型：`com.mkdir800.nightsea.lrc`；页面路由 `pages/Index`、Ability 名称等 `module.json5` 配置不变。
- Widget form `name`：`music_controls_card`、`music_control_card` 及其他既有 `music_*` form 名保持不变（本轮仅重命名 `.ets` 文件名/struct 与更新 `form_config.json` 的 `src` 路径；保留 `music_controls_card`/`music_control_card` 的用户卡片实例可用）。

### 2.5 资源 key 与用户可见文案

- 本轮**不改任何资源 key 与文案值**：`entry/src/main/resources/base|en_US/element/string.json` 中全部 `webdav_*`、`import_from_webdav*`、`nas_protocol_webdav_*` 等 key 及其中英文值、`Toast提示文案清单.md` 中对应 key 均保持原样（代码只改符号名，`NasErrorMapping` 等仍返回原 `webdav_*` key 字符串）。
- 备注：`webdav_unsupported` 文案为“不支持 WebDAV”，但可能用于跨协议通用 `UNSUPPORTED` 错误，列为后续可选修正项。

### 2.6 日志标签（非持久化，但旧日志检索需要注意）

本轮统一以下 logger scope，旧→新对应：
- `'WebDav'` → `'Nas'`
- `'WebDavUpload'` → `'NasUpload'`
- `'Cache'` → `'Storage'`（仅持久化/存储层日志）
- 旧调试标签 `MINI_DEBUG` → `'MiniPlayer'`

## 3. 旧代码名 → 新代码名映射摘要

> 仅代码/文件改名，不涉及数据迁移。

### 3.1 NAS / WebDav 子系统

- 模型：`WebDavConnection`→`NasConnection`、`WebDavEntry`→`NasEntry`、`WebDavErrorKind`→`NasErrorKind`、`WebDavError`→`NasError`、`WebDavBrowserItem`→`NasBrowserItem`；文件 `model/WebDavConnection.ets`→`model/NasConnection.ets`、`model/WebDavBrowserItem.ets`→`model/NasBrowserItem.ets`。
- common：`WebDavPath.ets` 拆为 `common/NasPath.ets`（通用远端路径/副标题）+ `service/nas/WebDavUrl.ets`（WebDAV URL 帮助函数）；`webDavConnectionSubtitle`→`nasConnectionSubtitle`；`WebDavDedup.ets`→`NasDedup.ets`（`WebDavSourceRef`→`NasSourceRef`、`parseWebDavSourceValue`→`parseNasSourceValue`、`webDavStableFileKey`→`nasStableFileKey`）。
- service 目录：`service/webdav/`→`service/nas/`；`WebDavClient`→`NasClient`；`WebDavConnection{Store,Repository,Controller,Sync}`→`NasConnection*`；`WebDavSecretStore`→`NasSecretStore`；`WebDavPasswordState/Status/resolveWebDavPasswordState`→`Nas*`；`WebDavAuthPromptController`→`NasAuthPromptController`；`WebDavBrowseController/Actions`→`Nas*`；`WebDavImport{Controller,Core,Rules}`→`NasImport*`（类型 `WebDavImport*`→`NasImport*`）；`WebDavDownload{Controller,Queue,Service}`→`NasDownload*`；`WebDavUpload{Controller,Service,Rules}`→`NasUpload*`；`WebDavOnlineMetadata*`→`NasOnlineMetadata*`；`WebDavStreamSource`→`NasStreamSource`；`WebDavStreamRules`→`NasStreamRules`（`findSavedWebDavConnection`→`findSavedNasConnection`）；`WebDavErrorMapping`→`NasErrorMapping`（函数 `webDav*`→`nas*`，返回资源 key 不变）；`WebDavRetryRules.ets` 拆为 `NasUploadRetryRules.ets` + `WebDavMoveRetryRules.ets`。
- 保留 WebDAV 专用：`WebDavXml.ets`、`WebDavDiscoveryRules.ets`、`WebDavDiscoveryService.ets`、`WebDavRcpPut.ets`、`WebDavRedirectRules.ets`、`WebDavRemoteCleanup.ets`、`WebDavUploadCleanupRules.ets`、`WebDavMoveRetryRules.ets`、WebDAV URL helpers、WebDAV 端口常量/协议值。
- UI：`pages/index/sheets/webdav/`→`pages/index/sheets/nas/`；`WebDavContentView`→`NasConnectionManagerView`；`WebDavConnectionListView`→`NasConnectionListView`；`WebDavConnectionFormView`→`NasConnectionFormView`；`WebDavImportSheet`→`NasConnectionSheet`；`WebDavLoginPrompt`→`NasLoginPrompt`；`WebDavDiscoveryMenu`→`NasDiscoveryMenu`；`SheetKind.WEBDAV_IMPORT`→`SheetKind.NAS_CONNECTIONS`（值 15 不变）；`ImportSheet.onImportWebDav`→`onOpenNasConnections`；`handleWebDavImportBack`→`handleNasConnectionsBack`。
- `PlayerViewModel`：`webdavImporter`→`nasImportController`、`nasImporter`→`nasBrowseController`；`PlayerHosts/LibraryHosts.webdavImport`→`nasImport`；`refreshWebDavConnections`→`refreshNasImportConnections`、`refreshNasConnections`→`refreshNasBrowseConnections`。

### 3.2 在线播放 → NAS 播放

- `OnlinePlaybackQueue`→`NasPlaybackQueue`；`OnlinePlaybackController`→`NasPlaybackController`（`OnlinePlaybackAudio/CoverCache/Host`→`NasPlayback*`）；`OnlineLyricsMemory`→`NasLyricsMemory`；测试同步改名。
- `Song.onlineOnly`→`Song.nasOnly`（仅内存字段；`ContinuationSnapshot.onlineOnly` 保留原名）。
- `PlayerViewModel`/hosts：`onlineSong`→`nasSong`、`onlineQueue`→`nasQueue`、`onlineQueueVersion`→`nasQueueVersion`、`onlinePlayback`→`nasPlayback`、`isOnlinePlayback`→`isNasPlayback`、`getOnlineSong/setOnlineSongState/bumpOnlineQueueVersion`→`getNasSong/setNasSongState/bumpNasQueueVersion`、`saveOnlineCover`→`saveNasCover`、`notifyOnlineCoverChanged`→`notifyNasCoverChanged`、`prepareOnlineSong/activateOnlineSong/setOnlineSong/startOnlineTarget`→`prepareNasSong/activateNasSong/setNasSong/startNasTarget`、`onlineSessionToken`→`nasSessionToken`、`nextOnline/previousOnline/playOnlineIndex/leaveOnlineMode`→`nextNasSong/previousNasSong/playNasIndex/leaveNasMode`。
- `AudioService.loadOnline`→`loadNasStream`；`onlineMediaSource`→`nasMediaSource`；UI props `onlineOnly`/`nasOnline`→`nasOnly`；`downloadPlayerMenuOnlineSong`→`downloadPlayerMenuNasSong`、`openPlayerMenuOnlineInfo`→`openPlayerMenuNasInfo`、`downloadOnlineImport`→`downloadNasImport`、`downloadOnlineSong`→`downloadNasSong`。
- `playerOpenSeq`→`continuationOpenPlayerRequestId`（Index：`handledPlayerOpenSeq`→`handledPlayerOpenRequestId`）；`cloudPlayRequestId`→`playRequestGeneration`、`bumpCloudPlayRequestId`→`bumpPlayRequestGeneration`。
- 其余接续/队列/信息面板命名：`leaveForOnlinePlayback`→`leaveForNasPlayback`、`restoreOnlinePlayback`→`restoreNasPlayback`、`currentOnlineSong`→`currentNasSong`、`cloneOnlineSong`→`cloneNasSong`、`clearOnlineQueueByUser`→`clearNasQueueByUser`、`SongInfoSheet.onlineConnectionName`→`nasConnectionName`；NAS 测试默认函数与 describe 名统一为 `nas*`（`nasConnectionSyncTest`、`nasDedupTest`、`nasErrorMappingTest`、`nasImportRulesTest`、`nasPlaybackTest`、`nasPlaybackControllerTest`、`nasLyricsMemoryTest` 等）。

### 3.3 其他服务/模型/common/Widget

- `ImportNotificationService`→`ImportSyncNotificationService`（`importNotificationService`→`importSyncNotificationService`、`MEDIA_TASK_NOTIFICATION_ID`→`IMPORT_SYNC_NOTIFICATION_ID`，值 1001 不变）。
- `SongInfoService`→`SongFileInfoService`（`SongTechnicalInfo`→`SongFileTechnicalInfo`）；`SongInfoCopy`→`SongCopyText`。
- `SongSaveService`/`SongSaveStatus`→`SongExportService`/`SongExportStatus`。
- `CoverService`/`CoverResult`→`OnlineCoverService`/`OnlineCoverResult`；`LyricsService`/`LyricsResult`→`OnlineLyricsService`/`OnlineLyricsResult`。
- `service/cache/`→`service/storage/`；`CacheService`→`LibraryStorageService`；`CacheAccess`→`LibraryDataAccess`；`CacheLifecycleAccess`→`LibraryStorageLifecycle`；`LibraryCacheAccess`→`LibraryStorageAccess`；`LoadStatus.ets`→`LibraryLoadStatus.ets`；`clearAll()`→`clearLyricsAndCoverCaches()`。
- `AudioImportStore`→`AudioImporter`；`CloudAudioFileStore`→`CloudAudioFileAccess`；`CloudAudioFile`→`CloudAudioUploadFile`；`AudioFileCacheAccess`→`AudioFileAccess`；`removeCloudAudioCopy`→`removeUploadedAudioCopy`、`removeCloudLibraryAudioCopy`→`removeRestoredAudioCopy`、`removeLegacyCloudAudioCopy`→`removeLegacyCloudAudioCache`。
- `CloudSyncService`→`CloudTableSyncService`（`cloudSyncService`→`cloudTableSyncService`）；`ensurePlaylistSetup`→`ensureSyncSetup`；`LyricsCloudSyncService`→`CloudLyricsSyncService`；`CloudUploadJournalCloudService`→`CloudUploadJournalCloudAdapter`。
- `LoudnessTagService`→`AudioTagService`；`LoudnessScanTask.ets`→`AudioTagScanTask.ets`；`isTagWritableAudioFile`→`isHeaderOnlyLoudnessTagFormat`。
- `Id3CoverParsing.ets`→`Id3TagParsing.ets`（`Id3CoverData`→`Id3PictureData`；测试同步）。
- `AudioMetadataWriter`→`AvSessionMetadataWriter`（`metadataWriter`→`avSessionMetadataWriter`）；`CoverLoader`→`CoverLoadGuard`；`CoverUtil.ets`→`CoverSelection.ets`（`firstCoverPath`→`firstAvailableCoverPath`）。
- `SongShareController`→`SongShareExportController`（`SongShareHost`→`SongShareExportHost`、VM/host `songShare`→`songShareExport`）。
- Widget：`MusicControlsCard.ets`→`MusicTransportCard.ets`（struct 同步）；`MusicControlCard.ets`→`MusicPlayerCard.ets`（struct 同步）；`form_config.json` 仅 `src` 更新，`name` 不变。
- `EntryBackupAbility` 模板日志 tag `testTag`→`NightSea`。

### 3.4 Viewmodel / Pages / Components 一致性

- `PlayerViewModel` 字段：`playlistManager`→`playlistController`、`libraryOps`→`libraryMutation`、`lyricsSignals`→`lyricsUiSignals`；`bumpLyricsSourceVersion`→`recomputeLyricsSourceSignature`；`LyricsPage.lyricsSource`→`lyricsDataSource`。
- `PlaylistSummaryCache.ets`→`PlaylistSummary.ets`（`NightSeaPlaylistSummary`→`PlaylistSummary`）；`PlayAllHeader`→`LibraryActionRow`；`AddPlaylistTile`→`AddEntryTile`；`PlayerSpeedEntryBar`→`PlaybackSpeedEntryBar`；`pages/index/LibraryTabs.ets`→`LibraryTabOrder.ets`（测试同步）。
- `CreatePlaylistSheet`→`PlaylistNameSheet`（`CreateContent`→`PlaylistNameContent`）；`SheetKind.CREATE`→`SheetKind.PLAYLIST_NAME`（值 4 不变）；`openCreateSheet`→`openPlaylistNameSheet`、`openRenameSheet`→`openRenamePlaylistSheet`、`closeCreateSheet`→`closePlaylistNameSheet`、`cancelCreateSheet`→`cancelPlaylistNameSheet`、`confirmCreatePlaylist`→`confirmPlaylistName`、`createName`→`playlistNameDraft`、`createParent`→`playlistNameParent`、`getPickerCreateParent`/`setPickerCreateParent`/`setPickerCreateName`→`getPickerPlaylistNameParent`/`setPickerPlaylistNameParent`/`setPickerPlaylistNameDraft`。
- 上传目标词根：`SheetKind.UPLOAD_OPTIONS`→`UPLOAD_TARGET`（值 18 不变）；`SheetSession.uploadMenu*`→`uploadTarget*`；`onOpenUploadMenu`→`onOpenUploadTargets`；`pendingUploadMenu*`→`pendingUploadTarget*`。
- `invalidateBlockedListCaches`→`invalidateVisibleItemKeys`；`refreshBlockedSources`→`refreshSourcesAndVisibleItems`；`cloudSourceFilterAvailable`→`cloudLibraryAvailable`（连同 `get/set/isCloudSourceFilterAvailable`→`get/set/isCloudLibraryAvailable`、`onCloudSourceFilterAvailableChanged`→`onCloudLibraryAvailableChanged`、`detailCloudSourceAvailable`→`detailCloudLibraryAvailable`）。
- 音乐文件夹同步域统一 `MusicFolder*` 前缀（`FolderSyncHost`→`MusicFolderSyncHost`、`FolderSyncRun`→`MusicFolderSyncRun`、`FolderRegistryHost`→`MusicFolderRegistryHost`、`FolderAutoSyncScheduler`/`Host`→`MusicFolderAutoSyncScheduler`/`Host`、`FolderAutoSyncScheduler.ets`→`MusicFolderAutoSyncScheduler.ets`、`FolderSidecarLyricsImporter`/`Host`→`MusicFolderSidecarLyricsImporter`/`Host`、`FolderSyncRules.ets`→`MusicFolderSyncRules.ets`、`FolderSyncGuard.ets`→`MusicFolderSyncGuard.ets`、`FolderSyncResult`/`FolderSyncSnapshot`→`MusicFolderSyncResult`/`MusicFolderSyncSnapshot`；测试同步改名为 `MusicFolderSyncGuard/Result/Rules.test.ets`；通用 `FolderPath`/`FolderSongCounts` 不变）。
- 文件夹名/资源 key 仍保留原值；注释/日志/文档同步更新；`pages/SettingsCloudController.ets`→`pages/settings/SettingsCloudController.ets`；`PlayerViewModel` 及 MiniPlayer/ImportController 调试日志 tag 统一为 `MiniPlayer`/`PlayerVM`。

## 4. 后续可选迁移事项（本轮未做）

1. 资源 key 全量 `webdav_*`/`import_from_webdav*`→`nas_*`：需同步 `base/en_US string.json`、所有 `$r('app.string.xxx')` 字面量、`I18n.t('webdav_...')`、`NasErrorMapping` 返回字符串、`Toast提示文案清单.md`，建议单独 i18n 变更并保留旧 key 一个版本兼容。
2. `ContinuationSnapshot.onlineOnly` 字段名统一为 `nasOnly`：需 `schemaVersion` 升级、源端/目标端双字段写入（旧 `onlineOnly` + 新字段）至少一个版本，确认旧设备互通策略后再做。
3. 缓存目录 `cacheDir/webdav`、`cacheDir/webdav-tab`→`nas`/`nas-tab`：需一次性清理旧目录或初始化迁移，避免残留占用。
4. `webdav_unsupported` 文案与通用 `UNSUPPORTED` 错误语义不一致，可单独改为 NAS/远端通用文案。
5. `MusicFolderService` 与 `PathKey`/`FolderPath` 重复包装、`MusicFolderService` 内含 fingerprint 逻辑可按职责拆分（非命名问题）。
6. 历史文档 `docs/god-object-audit.md`、`docs/performance-redundancy-audit.md` 已加入命名更新说明并保留历史行文（未逐条回写行号）；`docs/webdav-import.md` 已更名为 `docs/nas-import.md` 并同步新命名。
