# NightSea 历史命名与可改名项审计（2026-12-20）

> 目的：汇总当前代码中因历史遗留、命名与功能不符而**可以改名**的类、接口、方法、函数、字段、模块/文件、常量、UI struct 与单测名称；所有条目均基于 2026-12-20 当前工作区只读扫描并核对实现。
> 口径：**符号名为主、行号为辅**；行号会随后续改动漂移，实际改名/清理前请先用符号名全局 `grep` 复核。
> 配套文档：[docs/naming-compatibility.md](naming-compatibility.md)（上一轮命名清理的约定与**不可改**的持久化/跨设备/外部标识）。
> 本轮只做审计记录，不修改任何业务代码。

## 风险级别

| 级别 | 含义 |
|---|---|
| **R0** | 死代码 / 测试专用 / 文件内私有，改动零行为风险 |
| **R1** | 项目内导出符号（多调用点/单测），纯重命名 |
| **R2** | 日志 tag、用户可见资源 key / 文案、运行期缓存目录名 |
| **R3** | 持久化数据 / 跨设备 / 外部契约——**只记录，不可直接改名** |

---

## 1. 专节：WebDav 命名但职责不限于 WebDAV

上一轮清理已把大部分 `WebDav*` 改为 `Nas*`，但以下位置仍用 WebDAV 词根命名，实际覆盖 **WebDAV / SMB / DLNA 全部 NAS 协议**或已经脱离 WebDAV（错误映射、UI 通用状态、资源键等）。

### 1.1 应改名的标识符（R1）

| 位置 | 现名 → 建议新名 | 依据 / 关联位置 |
|---|---|---|
| `entry/src/main/ets/service/smb/SmbClient.ets:20,63` | `smbNativeErrorToWebDav` → `smbNativeErrorToNas` | SMB 原生错误转为统一 `NasError`，与 WebDAV 无关 |
| `entry/src/main/ets/service/nas/NasImportController.ets:374` | `startAdd` → `startAddWebDav` | 建的是 TLS + `defaultWebDavPort(true)` 的 WebDAV 草稿；与 `startAddSmb`(:389) / `startAddDlna`(:413) 并列；调用点 :354 `chooseProtocolWebDav`、:407 |
| `entry/src/main/ets/service/nas/NasImportController.ets:406` | `startAddFromDiscovery` → `startAddWebDavFromDiscovery` | 参数为 `WebDavDiscoveryCandidate`；对照 `startAddFromSmbCandidate`(:430)、`startAddFromDlnaCandidate`(:424)；调用 `pages/index/sheets/nas/NasProtocolChooserView.ets:203` |
| `entry/src/main/ets/service/nas/NasImportController.ets:437`（字段 :99） | `takePendingDiscoveryCandidate` → `takePendingWebDavDiscoveryCandidate`；`pendingDiscoveryCandidate` → `pendingWebDavDiscoveryCandidate` | 对照 `takePendingSmbDiscoveryCandidate`(:444) / `pendingSmbDiscoveryCandidate`(:100)；调用 `pages/index/sheets/nas/NasConnectionFormView.ets:81`；字段在 :118/237/289/304/316/341/375/390/414/451 重置，需同步 |
| `entry/src/main/ets/pages/index/sheets/nas/NasDiscoveryMenu.ets:45-47` | WebDAV 专用入参 `scanning` / `candidates` / `onPick` → `webdavScanning` / `webdavCandidates` / `onPickWebDav` | 同组件已有 `dlnaScanning` / `dlnaCandidates` / `onPickDlna` 与 `smb*`（:48-53）；调用点 `NasProtocolChooserView.ets:266-270`；内部引用 :115、:153、:157、:161、:267 同步 |
| `entry/src/main/ets/pages/index/sheets/nas/NasProtocolChooserView.ets:42-43,50,58,200` | `discoveryScanning` → `webdavDiscoveryScanning`；`discoveryCandidates` → `webdavDiscoveryCandidates`；`discoveryService` → `webdavDiscoveryService`；局部 `listener` → `webdavListener`；`pickDiscoveredCandidate` → `pickWebDavCandidate` | 同文件已有 `dlnaDiscovery*` / `smbDiscovery*`（:44-52）与 `pickDlnaCandidate` / `pickSmbCandidate`（:206、:212）；同步 :59、:63、:65、:69、:75、:117-118、:145-146、:157、:183-186、:266-267 |
| `entry/src/main/ets/pages/index/sheets/nas/NasConnectionFormView.ets:81,236` | 局部 `candidate` → `webdavCandidate`；`applyDiscovered` → `applyDiscoveredWebDav` | 对照同文件 `smbCandidate`(:85) 与 `applyDiscoveredSmb`(:250) |
| `entry/src/main/ets/service/nas/WebDavDiscoveryService.ets:19-22,56,96,105-106,183` | 监听器回调 `onDiscoveryCandidates` / `onDiscoveryScanning` / `onDiscoveryUnavailable` → `onWebDavCandidates` / `onWebDavScanning` / `onWebDavUnavailable` | 接口 `WebDavDiscoveryListener` 本身是 WebDAV 专用，但成员名缺少 WebDav 前缀；对照 `DlnaDiscoveryListener`（`service/dlna/DlnaDiscoveryService.ets:26-29`）与 `SmbDiscoveryListener`（`service/smb/SmbDiscoveryService.ets:20-22`）的 `onDlna*` / `onSmb*`；同步 `NasProtocolChooserView.ets:58-73,157-161,183-187`，并 grep 单测 |
| `entry/src/main/ets/model/NasConnection.ets:8,17,22-24` + `common/NasPath.ets:96-98` | `defaultWebDavPort` / `resolveWebDavPort`（边界项） | `defaultConnectionPort` 对非 SMB 协议（含 DLNA）回退到 `defaultWebDavPort`，`nasConnectionSubtitle` 也用它判断端口省略；建议保留 WebDAV helper 语义，另抽协议无关 `DEFAULT_REMOTE_HTTP/HTTPS_PORT`；`resolveWebDavPort` 生产 0 引用（仅 `NasPath.test.ets` 使用），可删或标为测试 helper |

### 1.2 名称可保留、但字面量跨协议（R3，不可改）

| 位置 | 字面量 / 名称 | 说明 |
|---|---|---|
| `entry/src/main/ets/common/NasDedup.ets:5` | `NAS_SOURCE_PREFIX = 'webdav://'` | 所有协议远端来源去重键前缀；改前缀需迁移已导入歌曲 `sourcePath` / `sourceFolder` / `dedupKey` |
| `entry/src/main/ets/common/NasPath.ets:63-66` | `remoteKey()` 返回 `webdav://<connectionId><path>` | 同上；函数名本身协议无关，仅字面量是历史前缀 |
| `entry/src/main/ets/service/nas/NasImportRules.ets:73` | `sourceFolder = \`webdav://${connection.id}...\`` | 同上（写入 NAS 导入来源歌曲） |
| `entry/src/main/ets/service/nas/NasSecretStore.ets:6` | `ALIAS_PREFIX = 'nightsea.webdav.'` | 所有协议 NAS 密码的 AssetStore 别名前缀；旧密码仍按此读取 |
| `entry/src/main/ets/service/nas/NasImportController.ets:102`、`viewmodel/PlayerViewModel.ets:510` | 构造参数默认 `tempDirName = 'webdav'`、传 `'webdav-tab'` | 所有协议下载/导入共用的运行期临时目录名（cacheDir 下）；与 `docs/naming-compatibility.md §4.3` 后续可选迁移对应 |
| `entry/src/main/ets/service/nas/DiscoveryOrderRules.ets:2-16` | `WEBDAV_DISCOVERY_ORDER_PREFIX = 'webdav:'`、`webdavDiscoveryOrderKey()` | 仅 WebDAV 候选 key，同文件已有 `dlna*` / `smb*` 对等函数；名称准确，勿误改；新增协议时不要用 webdav 泛称 |
| `entry/src/main/ets/model/NasConnection.ets:30-33`、`service/nas/NasImportController.ets:350` | `PROTOCOL_WEBDAV = 'webdav'`、`chooseProtocolWebDav()` | 协议值与 WebDAV 专用入口，正确 |

### 1.3 资源键 / 用户可见文案：`webdav_*` 被 SMB/DLNA 复用（R2，单列 i18n 批次）

- 基目录：`entry/src/main/resources/base/element/string.json` 与 `entry/src/main/resources/en_US/element/string.json`。中英文值已核对：多数文案本身已是协议无关的“连接 / NAS”语义，但**键名**仍是 `webdav_*`，且被所有 NAS 协议共用。
- 复用的代表键（按用途分组）：
  - 面板 / 表单 / 增删改：`webdav_title`、`webdav_add_connection`、`webdav_edit_connection`、`webdav_delete`、`webdav_delete_title`、`webdav_delete_message`、`webdav_cancel`、`webdav_save`、`webdav_connect`、`webdav_test_connection`、`webdav_name*`、`webdav_host*`、`webdav_port*`、`webdav_path*`、`webdav_username*`、`webdav_password*`、`webdav_empty_connections`、`webdav_url_preview`、`webdav_test_success`（`pages/index/sheets/nas/NasConnectionListView.ets`、`NasConnectionSheet.ets`、`NasConnectionFormView.ets`、`NasLoginPrompt.ets`、`NasConnectionManagerView.ets`、`pages/settings/SettingsSheets.ets`）。
  - 错误 / 鉴权：`webdav_login_title`、`webdav_login_message`、`webdav_login_required`、`webdav_login_action`、`webdav_auth_failed`、`webdav_io_failed`、`webdav_connect_failed`、`webdav_secret_save_failed`、`webdav_error_detail`、`webdav_error_named`、`webdav_error_with_detail`、`webdav_invalid_host`、`webdav_invalid_port`、`webdav_unsupported`（值：中文“不支持 WebDAV”/英文“WebDAV is not supported”）。`service/nas/NasErrorMapping.ets:87-124` 的 `nasErrorToastKey` 对**全部 NAS 错误**（含 SMB / DLNA / HTTP 下载器）返回 `webdav_*` key；调用方包括 `NasErrorMapping`、`NasConnectionController`、`NasUploadController`、`NasContinuationRestorer`、`NasPlaybackController`。
  - 发现 / 下载导入 / 在线播放：`webdav_discover_action`、`webdav_discover_stop`（`NasDiscoveryMenu.ets:391` 全部协议共用的“停止搜索”）、`webdav_download_import`（`PlayerMenu` / `ManageBar` / `SongActionSheet`）、`webdav_downloading`、`webdav_download_queued`、`webdav_import_skipped`、`webdav_import_failed`、`webdav_download_partial`、`webdav_cancel_download`、`webdav_cancel_download_message`、`webdav_continue_download`、`webdav_selected`、`webdav_select_all`、`webdav_clear_selection`、`webdav_empty_folder`、`webdav_stream_self_signed_unsupported`（通用 NAS 播放场景）、`import_from_webdav`、`import_from_webdav_hint`。
  - `online_*` 旧词也被 NAS 播放复用：`online_playback_failed`、`online_playback_unavailable`、`online_playback_mobile_data_warning`、`nas_online_a11y`（值已是 NAS 语义，key 仍含 online）。
- 真正 WebDAV 专用、建议保留的键：`webdav_badge`（值 WebDAV）、`nas_protocol_webdav_title` / `nas_protocol_webdav_desc`、`webdav_http`、`webdav_allow_self_signed`、`webdav_self_signed_warning/title/message/enable`、`webdav_http_insecure`、`webdav_dns_failed`、`webdav_tls_failed`、`webdav_cleartext_blocked`、`webdav_not_found`、`webdav_timeout`、`webdav_protocol_failed` 等 TLS/HTTP 语义项可按批复核。
- 迁移要求：需同步 `base` / `en_US` 两份 `string.json`、所有 `$r('app.string.xxx')` 与 `I18n.t('...')`、`NasErrorMapping` 返回 key、`Toast提示文案清单.md`；建议旧 key 保留一个版本兼容（同 `docs/naming-compatibility.md §4.1`）。

### 1.4 注释中的 “WebDAV 限定” 漂移（非标识符）

跨协议模块的注释仍写“WebDAV …”，实施改名批次时建议 `grep -in webdav entry/src/main/ets` 复核并改为 “NAS（WebDAV/SMB/DLNA）”：

- `service/nas/NasImportController.ets:51`（“WebDAV 连接、浏览、下载与导入的状态机”）
- `service/nas/NasBrowseController.ets:20`、`NasConnectionController.ets:35`、`NasConnectionRepository.ets:33`、`NasConnectionStore.ets:23`、`NasSecretStore.ets:31`
- `service/nas/NasDownloadController.ets:27`、`NasDownloadService.ets:42`、`NasUploadService.ets:44`
- `pages/index/NasLibraryAdapter.ets:18`、`service/nas/NasErrorMapping.ets:4,54`
- `service/nas/NasClient.ets:204,281`（`moveFile` / `createDirectory` 注释只写 WebDAV MOVE / MKCOL，但均有 SMB 分支）
- `model/NasBrowserItem.ets:3`、`model/NasConnection.ets:52`（`protocolConfig` 注释只提 webdav）
- `service/AudioService.ets:405`、`viewmodel/controllers/NasPlaybackController.ets:48`、`viewmodel/controllers/ImportController.ets:358`
- `pages/index/sheets/nas/NasConnectionManagerView.ets:13`、`pages/settings/SettingsSheets.ets:622`、`components/GridSurface.ets:29`
- 合理保留：`common/SmbRules.ets:113` 是说明与 WebDAV 解析行为一致，属于正确引用。

### 1.5 单测命名残留

| 位置 | 现名 → 建议 | 原因 |
|---|---|---|
| `entry/src/test/NasImportRules.test.ets:38,56` | `same_webdav_endpoint_ignores_identity` / `clone_webdav_connection_copies_all_fields` → `same_nas_endpoint_*` / `clone_nas_connection_*` | 测的是协议无关的 `sameNasEndpoint` / `cloneNasConnection` |
| `entry/src/test/NasDedup.test.ets:58` | `parses_webdav_source_and_folder_root` → `parses_nas_source_with_legacy_webdav_prefix` | 测 `parseNasSourceValue`；输入沿用持久化旧前缀 `webdav://` |
| `entry/src/test/WebDavUploadResilienceRules.test.ets:1-28` | 拆分 / 分组 | 同一用例集混测 WebDAV 专用规则与跨协议的 `NasUploadRetryRules`；建议拆出 `NasUploadRetryRules.test.ets` 或在 describe 内分组改名 |
| `entry/src/test/DlnaRules.test.ets:355` | `caches_dlna_entries_and_resolves_webdav_client_dispatch` → `...resolves_nas_client_dispatch` | 实际测协议无关的 `isNasUploadConnection` / `nasStableFileKey`（含 webdav + dlna） |
| `entry/src/test/DiscoveryOrderRules.test.ets:12` | `prefixes_webdav_and_dlna_order_keys` → `prefixes_protocol_order_keys` | 实际同时断言 smb key |
| `entry/src/test/NasErrorMapping.test.ets:56-64` 等 | 随 1.3 资源键批次一起改 | 断言 `webdav_*` key，本轮只记录 |

### 1.6 明确“WebDAV 专用、不要误改”

- 文件：`service/nas/WebDavXml.ets`、`WebDavUrl.ets`、`WebDavRcpPut.ets`、`WebDavRedirectRules.ets`、`WebDavMoveRetryRules.ets`、`WebDavRemoteCleanup.ets`、`WebDavUploadCleanupRules.ets`、`WebDavDiscoveryRules.ets`、`WebDavDiscoveryService.ets`（发现只查询 `_webdav._tcp` / `_webdavs._tcp`）。
- 符号：`buildWebDavUrl` / `buildWebDavBaseUrl`、`parseWebDavMultiStatus`、`scheduleWebDavDeleteUrl`、`webdavDiscoveryOrderKey`、`WEBDAV_DISCOVERY_ORDER_PREFIX`、`PROTOCOL_WEBDAV`、`chooseProtocolWebDav`、`WebDavDiscoveryCandidate`、`WebDavRcpPut` 等。

---

## 2. 名实不符（P1，高置信）

> 状态（2026-12-20）：其中属于 P2 的私有/内部项已按 §7.4 改名（`adoptLegacySchema`→`runV1BaselineMigrations`、`migrateLegacySongsTable`→`archiveLegacySongsTable`、`rebuildSongCoversIfNeeded` 拆出 `dropLegacyCoversTable`、`CloudSyncConfigStore.load`→`loadAndReconcileCache`、`repairStaleDeleteLogs`→`deleteStaleDeleteLogRows`、`handleProgress`→`onSyncProgress`、`PlayStatsController.load`→`loadAndMigrate`、`MusicFolderRegistry.loadMusicFolderUris`→`loadAndMigrateMusicFolderUris`、`CloudUploadJournal` 两项、`CloudCoverController.buildCoverRows`、`CloudContinuationLoader.ensureContinuationSongEntry`、`PlayerViewModel` 私有方法与 `CloudLibraryController` 透传），表中保留旧名作审计记录；其余公开 API 项仍待 P4。详见 §7.16。

| 位置 | 现名 → 建议新名 | 实际行为（简证） | 影响面 |
|---|---|---|---|
| `entry/src/main/ets/service/NightSeaDatabase.ets:373` | `adoptLegacySchema` → `runV1BaselineMigrations` | 改名归档 `songs`、删 `songs_legacy_*`、补列回填、重建 5 张表；不止“adopt”（属老版本兼容，清理前不可删） | 3 处 |
| `entry/src/main/ets/service/NightSeaDatabase.ets:279` | `migrateLegacySongsTable` → `archiveLegacySongsTable` | 只把旧 `songs` 改名成 `songs_legacy_<ts>` 并建空表，不迁行 | 2 处 |
| `entry/src/main/ets/service/NightSeaDatabase.ets:444` | `rebuildSongCoversIfNeeded` → 拆出 `dropLegacyCoversTable` | 即使结构已匹配也无条件 `DROP TABLE IF EXISTS covers` | 2 处 |
| `entry/src/main/ets/service/cloud/CloudSyncConfigStore.ets:56` | `load` → `loadAndReconcileCache` | 恢复意图/镜像漂移时会写 Preferences（`persistRecoveredIntent`/`syncMirror`） | 1 个生产调用方 |
| `entry/src/main/ets/service/CloudTableSyncService.ets:308` | `loadCachedState` → `loadAndApplyCachedState` | 写审计、更新 `appUiState`、启停文件同步、调度重试/登录恢复 | 4 处 |
| `entry/src/main/ets/service/CloudTableSyncService.ets:684` | `markCloudSyncEnabled` → `recordCloudSyncIntent` | 写偏好、更新状态、启文件同步、通知监听器、排持久化重试 | 10 处 |
| `entry/src/main/ets/service/CloudTableSyncService.ets:718` | `applyCloudSyncEnabled` → `startOrStopCloudSync` | 初始化/注册表并启动同步，或清定时器/中止同步/注销 autoSync | 7 处 |
| `entry/src/main/ets/service/CloudTableSyncService.ets:1126` | `repairStaleDeleteLogs` → `deleteStaleDeleteLogRows` | 只执行 DELETE 并返回删除条数 | 2 处 |
| `entry/src/main/ets/service/CloudTableSyncService.ets:1515` | `handleProgress` → `onSyncProgress` | 1500 行类里的泛名回调 | 2 处 |
| `entry/src/main/ets/viewmodel/controllers/PlayStatsController.ets:31` | `load` → `loadAndMigrate` | 把旧歌曲 id 键统计迁移成 `SongKey` 并保存、写 `playStatsKeyedBySongKey` | 1 个调用方 |
| `entry/src/main/ets/viewmodel/controllers/PlaylistController.ets:68` | `loadPlaylistMemberships` → `loadAndBackfillMemberships` | 补建/写回缺失成员行并重建歌单歌曲 ID | 5 处 |
| `entry/src/main/ets/viewmodel/controllers/PlaylistController.ets:112` | `forceUploadLocalData` → `forceUploadLocalTables` | 实际上传 playlists、playlist members、songmeta、NAS connections；或迁到 Cloud 控制器 | 2 处 |
| `entry/src/main/ets/viewmodel/controllers/PlaylistController.ets:200` | `rebuildPlaylistSongIds` → `rebuildAndPersistPlaylistSongIds` | 修改歌单、保存并 bump 歌单版本 | 7 处 |
| `entry/src/main/ets/viewmodel/controllers/PlaylistController.ets:391` | `ensureFavoritesPlaylist` → `ensureAndNormalizeFavoritesPlaylist` | 还会修正收藏歌单名称、时间戳、位置 | 3 处 |
| `entry/src/main/ets/viewmodel/controllers/BlocklistController.ets:75` | `loadBlockedStates` → `loadAndReconcileBlockedStates` | 用旧 `blockedIds` 补状态行并持久化 | 6 处 |
| `entry/src/main/ets/viewmodel/controllers/BlocklistController.ets:139` | `reloadBlockedStatesFromCloud` → `syncBlockedStatesWithCloud` | 拉取后还会把本机较新/缺失记录回推云端 | 4 处 |
| `entry/src/main/ets/viewmodel/controllers/MusicFolderRegistry.ets:161` | `loadMusicFolderUris` → `loadAndMigrateMusicFolderUris` | 迁移旧 `folderUri`：写 `folderUris` 并清空旧键 | 2 处（私有） |
| `entry/src/main/ets/viewmodel/PlayerViewModel.ets:1299` | `loadLibraryState` → `initializeLibraryState` | 调 storage init、清理分享、归一化封面、裁剪歌单、收藏归一化、迁移 ID、重建索引、加载成员、初始化云端封面队列 | 2 处（私有） |
| `entry/src/main/ets/viewmodel/PlayerViewModel.ets:2317` | `clearCache` → `resetAndRebuildCaches` | 清歌词/封面缓存后马上重写 songs、重拉缺失封面、重载当前歌词 | 2 个页面调用点 |
| `entry/src/main/ets/viewmodel/PlayerViewModel.ets:2348` | `downloadCloudOnlySong` → `downloadCloudSongAndPlay` | 下载成功后如请求仍有效还会 `playIndex` | 7 处（私有） |
| `entry/src/main/ets/viewmodel/PlayerViewModel.ets:2778` | `syncCoverAfterForeground` → `detectBackgroundCoverChanges` | 只比较后台快照并递增 `coverForegroundSyncSeq`，不做同步 | 2 处（私有） |
| `entry/src/main/ets/viewmodel/PlayerViewModel.ets:2558` | `handleCloudSyncDisabled` → `clearCurrentCloudOnlySongOnSyncDisabled` | 只在当前曲是纯云端时做清理 | 4 处 |
| `entry/src/main/ets/viewmodel/PlayerViewModel.ets:2588` | `selectHighlightedSongIfNeeded` → `selectFirstVisibleSongIfNeeded` | 取 `visibleSongs()[0]`，不是任意高亮行 | 21 处含 host 回调 |
| `entry/src/main/ets/viewmodel/PlayerViewModel.ets:142,153` | `setUIContext` / `attachUI`（职责重叠）→ 合并或 `rebindUiAndAudioCallbacks` | 两者都设 `uiContext`；`attachUI` 还重绑 AudioService 回调与音量平衡 | 2 个调用点 |
| `entry/src/main/ets/service/CloudLyricsSyncService.ets:295,307` | `queueSave` / `queueClear` → `saveDetached` / `clearDetached` | 并无队列，直接 fire-and-forget 调 `save()` / `markCleared()` | 6 / 2 处 |
| `entry/src/main/ets/viewmodel/controllers/CloudUploadJournal.ets:122` | `recoverPendingUploads` → `cleanupAbandonedUploads` | 不续传；删除无 `songfiles` 行的 pending key 的 meta/封面/音频并清 journal | 6 处（`CloudAudioController.ets:583` 同名包装） |
| `entry/src/main/ets/viewmodel/controllers/CloudUploadJournal.ets:162` | `reconcileOrphanArtifacts` → `deleteOrphanCloudArtifactsOnce` | 一次性销毁孤儿 `songcovers`/`songmeta` 并写完成标记 | 4 处（`CloudAudioController.ets:588` 同名包装） |
| `entry/src/main/ets/viewmodel/controllers/CloudLibraryController.ets:285` | `pullCloudAudioFromCloud` → `syncCloudAudioAndReconcile` | 拉完 `songfiles` 还调用孤儿清理、推送 songmeta/songcovers | 9 处 |
| `entry/src/main/ets/viewmodel/controllers/CloudLibraryController.ets:315` | `refreshCloudAudioManagement` → `syncAndReloadCloudAudioManagement` | 等待并发同步，跑三表云优先同步后重载曲库 | 2 处 |
| `entry/src/main/ets/viewmodel/controllers/CloudLibraryController.ets:339` | `refreshPlaylistsNow` → `syncAndReloadPlaylistsNow` | 推待删/本地歌单、云同步后再从云端重载 | 4 处 |
| `entry/src/main/ets/viewmodel/controllers/CloudContinuationLoader.ets:60`（`CloudLibraryController.ets:764` 透传） | `ensureContinuationSongEntry` → `getOrInsertContinuationSongEntry` | 候补歌曲不存在时会插入曲库并保存 | 2 处 |
| `entry/src/main/ets/service/cloud/CloudTableRegistry.ets:105` | `ensurePlaylistsSchema` → `migratePlaylistsSchema` | 结构不匹配时会 DROP 重建或保数据重建表 | 2 处 |
| `entry/src/main/ets/service/cloud/CloudTableRegistry.ets:60` | `registerCore` → `registerPlaylistAndSongMetaTables` | 只注册 playlists/songmeta；建 8 张表在 `ensureCoreTables` | 2 处 |
| `entry/src/main/ets/service/cloud/CloudTableSetup.ets:81,106,131,156,178,204` | `ensurePlaylistMemberTable` / `ensureCoverTable` / `ensureBlockedStateTable` / `ensureSongFileTable` / `ensureLyricTable` / `ensureNasConnectionTable` → `register*Table` | 实际只调用 `CloudTableRegistry.registerTable` 注册云同步并加入表列表（建表在 `ensureCoreTables`），名称易被理解为“建表” | 各 3-8 处 |
| `entry/src/main/ets/service/AudioService.ets:708` | `stop` → `unloadAndReleasePlayer`（可选） | 销毁播放器、关 fd、清空 currentSong/位置/时长，不是普通停止 | 调用面大，建议保留公开 `stop` 门面 |
| `entry/src/main/ets/viewmodel/PlayerViewModel.ets:256,273` | `ensureNotificationPermission` / `ensureNotificationPermissionOnce` → `requestNotificationPermission*` | 会弹确认框、跳系统设置、调用 `requestEnable()` | 约 21 处含接口回调 |
| `entry/src/main/ets/viewmodel/controllers/LyricsController.ets:297` | `ensureLyricsForSave` → `prepareLyricsForSave` | 设保存加载标记、查云/在线、写缓存与云歌词、应用到 presenter | 8 处 |
| `entry/src/main/ets/service/FormCardService.ets:231` | `sync` → `publishPlaybackStateToWidgets` | 写快照、备默认封面、刷新模糊背景、推送所有卡片并清旧背景 | 3 处 |
| `entry/src/main/ets/service/FormCardService.ets:470` | `refreshDefaultCover` → `applyDefaultCoverAndPush` | 重建快照、写缓存、刷新背景、推送卡片、清理背景 | 2 处（私有） |
| `entry/src/main/ets/service/MusicFolderService.ets:342` | `isSourceMissing` → `probeSourceMissing` | 谓词内打开候选文件做 IO（ENOENT 判 true，其余按未知） | 少量调用 |
| `entry/src/main/ets/pages/Index.ets:564` | `onCloudSyncStatusChanged` → `onCloudBadgeChanged` | `@Monitor('vm.cloudBadge','vm.cloudAudioDownloadingIds')`，刷新徽标/下载 loading | 1 处 |
| `entry/src/main/ets/pages/index/IndexSheetRouter.ets:68` | `closeSettings` → `closeSettingsAndRefreshLibrary` | 还会重置设置控制器、刷新 NAS 连接、校验分组详情、同步来源/标签 | 3 处 |
| `entry/src/main/ets/pages/index/IndexSheetPresenter.ets:115` | `closeAllSheets` → `resetSheetUiState` | 不会关闭任何面板；`onSheetDisappear` 在关闭后清状态 | 2 处 |
| `entry/src/main/ets/pages/index/SongActionController.ets:129` | `next` → `playNext` | 执行“下一首播放”动作（`host.playNext` + toast） | 1 处入口 |
| `entry/src/main/ets/pages/index/SongActionController.ets:306,315` | `block` / `delete` → `requestBlock` / `requestDelete` | 只转发 host 确认对话框 | 各 1 处入口 |
| `entry/src/main/ets/pages/settings/SettingsCloudController.ets:283` | `syncManually` → `handleManualSyncTap` | force 待确认时打开确认弹窗，不执行同步 | 3 处 |
| `entry/src/main/ets/pages/settings/SettingsCloudController.ets:182` | `toggle(enabled)` → `setCloudSyncEnabled` | 入参是明确目标值、幂等，不是“翻转” | 29 处（跨类同名，注意别批量误改） |
| `entry/src/main/ets/pages/index/IndexManageController.ets:133` | `enterManageFromGroup` → `enterManageFromNasConnectionGroup` | 仅 NAS 根连接组 `managesConnections` 才继续 | 2 处 |
| `entry/src/main/ets/service/ImportSyncNotificationService.ets:27` | `prepare` → `checkNotificationPermission` | 只检查通知权限并更新 `enabled` | 3 处 |
| `entry/src/main/ets/service/ImportSyncNotificationService.ets:59` | `readEnabledSync` → `isNotificationEnabledSync` | 包装同步查询 `isNotificationEnabledSync()` | 3 处 |
| `entry/src/main/ets/viewmodel/controllers/ImportController.ets:151` | `enqueueExternalImport` → `enqueueAndStartExternalImport` | 入队后立刻 `consumeExternalImports()` 开始导入 | 2 处 |
| `entry/src/main/ets/viewmodel/controllers/ImportController.ets:233` | `updateSongContentHash(previous, refreshed, ...)` → `refreshSongContentHash` 并改参数名 | 实际写入的是 `refreshed.contentHash` 并更新 `existingByHash` 索引 | 1 处调用 |
| `entry/src/main/ets/viewmodel/controllers/CloudCoverController.ets:153` | `clear` → `resetQueueAndPendingUpdates` | 清恢复队列、写回 pending 更新、清预生成缓存，但保留 `cloudCoverRows` | 类内/少量调用 |
| `entry/src/main/ets/viewmodel/controllers/CloudCoverController.ets:186` | `flush` → `flushPendingCoverPaths` | 写回 song 的 coverPath 并 bump 封面版本 | 3 处 |
| `entry/src/main/ets/viewmodel/controllers/CloudCoverController.ets:215` | `buildCoverRows` → `prepareCoverRowsAndFiles` | 还会编码/写出云封面文件 | 3 处（私有） |
| `entry/src/main/ets/viewmodel/controllers/PlaylistPickerController.ets:167,172` | `isPickerSelected` / `isPickerChecked` → `isPickerNewlySelected` / `isEffectiveChecked` | 前者只看新增勾选集合，后者计算“已有 - 移除 + 新增” | 各 2 处 |
| `entry/src/main/ets/viewmodel/PlayerViewModel.ets:507-510` | `nasImportController` / `nasBrowseController` 两个字段都持 `NasImportController`（与真实 `service/nas/NasBrowseController` 类重名混淆；靠 `'webdav-tab'` 区分）→ `nasLibraryController` / `nasTabController` | 字段名暗示不同控制器类型，实际同类不同实例；同步 `onNasImporterViewChanged` → `onNasBrowseViewChanged` | 约 95 处，R1 大改 |

---

## 3. 历史遗留词根 / 约定不一致（P2）

### 3.1 NAS 播放里的 `Online` 词根残留

- `entry/src/main/ets/viewmodel/PlayerViewModel.ets:486,544,577` `buildOnlinePlaybackCache` / `buildOnlinePlaybackAudio` → `buildNasPlaybackCache` / `buildNasPlaybackAudio`
- `entry/src/main/ets/viewmodel/PlayerViewModel.ets:1985,1990` `playNasOnline` / `playNasOnlineAll` → `playNasQueue` / `playNasAll`；实现与调用：`viewmodel/controllers/NasPlaybackController.ets:72,87,91`、`pages/index/IndexBrowseController.ets:541,587`
- 局部变量：`PlayerViewModel.ets:1806` `wasOnline`、`:2074` `onlineIndex`、`:2449` `onlineSongs` → `wasNasPlayback` / `nasQueueIndex` / `nasQueueSongs`
- `entry/src/main/ets/viewmodel/controllers/NasLyricsMemory.ets:1,34` `ONLINE_LYRICS_CAPACITY` → `NAS_LYRICS_CAPACITY`
- `entry/src/main/ets/viewmodel/controllers/LyricsLocalFiles.ets:51-56` `onlineContent` → `nasLyricsContent`
- `entry/src/test/NasPlaybackController.test.ets:12-36` `OnlineState` / `OnlineAudioState` → `Nas*`
- `entry/src/main/ets/service/nas/NasOnlineMetadataController.ets:39,51,59,71` 家族 `NasOnlineMetadataTarget` / `Result` / `Host` / `Controller`：功能是 NAS 远端流元数据与内嵌封面读取（非互联网元数据）；按 `docs/naming-compatibility.md §1` “在线不再混用于 NAS 流播放”，可选改为 `NasStreamMetadata*`（引用：`pages/index/IndexBrowseController.ets:16-18,48,105-135,148-150`、`pages/index/NasLibraryAdapter.ets:8-9,15,179-210`）。前一轮文档保留此名，列为可选批次。
- `entry/src/main/ets/model/ContinuationSnapshot.ets:29` `onlineOnly`：**跨设备持久化字段，不改名**（见 `docs/naming-compatibility.md §2.4/§4.2`）。

### 3.2 MusicFolder 统一前缀只改了类型，字段/回调仍是裸 `folderSync*`

`docs/naming-compatibility.md §3.4` 约定音乐文件夹同步域统一 `MusicFolder*` 前缀，但只落实到类/类型；`PlayerViewModel`、hosts、UI 字段和方法仍用裸名：

- `entry/src/main/ets/viewmodel/PlayerViewModel.ets:365-378` `@Trace folderSyncing` / `folderAutoSyncing` / `folderSyncUri` / `folderSyncIndex` / `folderSyncTotal` / `folderSyncProcessed` / `folderSyncScanned` / `folderSyncBaseCount` / `folderSyncAddedCount`；`:481,511,514` 字段 `folderAutoSync` / `folderSync` / `musicFolders`；`:1224-1226` `folderSyncStartedAt` / `folderSyncProgressAt` / `folderSyncSession`
- `entry/src/main/ets/viewmodel/PlayerViewModel.ets:791,821,935-994,2707-2720` host 回调 `isFolderSyncing` / `removeSongsForFolderSync` / `setFolderSyncUri` / `getFolderSync*` / `setFolderSync*` / `isFolderAutoSyncEnabled` / `setFolderAutoSyncEnabled` / `pruneFolderAutoSyncKey`
- `entry/src/main/ets/viewmodel/hosts/LibraryHosts.ets:44,126-133,165-369`、`viewmodel/hosts/PlayerHosts.ets:36-46,67-77` 键 `folderSync` / `folderRegistry` / `folderAutoSync`、`removeSongsForFolderSync`
- `entry/src/main/ets/viewmodel/controllers/LibraryMutationController.ets:89`、`MusicFolderSyncController.ets:82,306` `removeSongsForFolderSync`
- `entry/src/main/ets/pages/settings/SettingsSheets.ets`、`SettingsSections.ets` 对 `vm.folderSyncing` / `vm.folderSync*` / `vm.folderSync` / `pruneFolderAutoSyncKey` 等引用
- 建议：统一为 `musicFolderSync*` / `musicFolderAutoSync*` / `musicFolderRegistry`、`removeSongsForMusicFolderSync`（纯内存字段/回调，不改持久化 key；R1 影响面大）。

### 3.3 旧“派生缓存”时代命名

> 状态（2026-12-20）：已完成（P2-B，commit `4f50095`）：`NightSeaPlayerRuntimeState`→`PlayerRuntimeState`、`PLAYER_CACHE_STATE`→`PLAYER_RUNTIME_STATE`、`accountCacheValid`→`accountStateValid`；`cachedAccountLoggedIn` 保留。

- `entry/src/main/ets/viewmodel/PlayerViewModel.ets:121-127,1101,2340-2345`：`NightSeaPlayerRuntimeState` / `PLAYER_CACHE_STATE` / `accountCacheValid` / `cachedAccountLoggedIn`。现在只保存账号登录标记的模块级运行时状态（`refactor/ARCHITECTURE-RULES.md §8` 明确不再缓存派生数据），名仍带 CACHE → `PlayerRuntimeState` / `PLAYER_RUNTIME_STATE` / `accountStateValid`（R1 私有）。

### 3.4 日志 tag 与 `cache` 变量名

> 状态（2026-12-20）：日志 tag 已完成（P1，commit `135185d`）；`cache` 变量改名已完成（P2-B，commit `4f50095`，`SongLibraryStore`→`songStore`、`PlaylistStore`→`playlistStore`、`SettingsAccess`→`settings`、`LibraryStorageService`→`storage`）。真实的 `Lyrics*` 缓存、`NasPlaybackController.cache`、`SongFileInfoService.cache` 与 §7.4 清单外的 `SongInfoPresenter.ets` 局部 `cache: LibraryDataAccess` 保留未改。

- 日志 tag：
  - `entry/src/main/ets/service/RdbUtils.ets:6,22,38,54` 默认 `tag = 'Cache'` → `'Storage'`
  - `entry/src/main/ets/service/storage/BlockedRepository.ets:91,123,157,181`、`PlaylistRepository.ets:133,163,205,229`、`PlayStatsRepository.ets:63,129`、`SongRepository.ets:137,161,273,300` 日志 scope `'Cache'` → `'Storage'`
  - `entry/src/main/ets/service/SongFileInfoService.ets:99` `'SongInfo'` → `'SongFileInfo'`
- 变量/参数 `cache` 实际持有存储服务或设置对象（建议 `storage` / `settings` / `songs` / `playlists`）：
  - `PlayerViewModel.ets:422`（`LibraryStorageService`）、`CloudContinuationLoader.ets:20`、`CloudLibraryReconciler.ets:21`、`CloudPlaylistMerger.ets:13`、`TrackNumberController.ets:19`、`SongShareExportController.ets:21`（均 `SongLibraryStore`/`PlaylistStore`）
  - `MusicFolderAutoSyncScheduler.ets:28`、`MusicFolderRegistry.ets:27`、`PlaybackPreferencesController.ets:56`（均 `SettingsAccess`）
  - `pages/index/LibrarySortStorage.ets`、`LibraryTabStorage.ets` 的参数
  - 另：`viewmodel/controllers/LyricsCloudSyncBridge.ets:17`、`LyricsController.ets:30`、`LyricsLocalFiles.ets:26`、`LyricsOnlineSearch.ets:21` 的 `cache: LyricsCacheAccess` 是真实歌词缓存，可保留。

### 3.5 其他约定不一致

- **Blocklist / Blocked 混用**：`BlocklistController` / `BlocklistBatchRules` 与 `BlockedState` / `BlockedRepository` / `BlockedSongsStore` / `blockedIds` / `blockedSongs` / `isBlocked` 并存。建议先定统一术语再批量改，本轮只记录。
- **播放导航不对称**：`viewmodel/PlayerViewModel.ets:1855,1867,1891` `next` / `previousTrack` / `previous`（`previous` 是“重播当前或上一首”）→ `nextTrack` / `previousOrRestart` / `previousTrack`；同步 `viewmodel/controllers/PlaybackNavigator.ets:62,86,109` 与调用点。
- **配置 setter 漂移**：`service/cloud/CloudSyncConfigStore.ets:268,272` `setAudioWifiOnly` / `setAutoUploadImported` vs `service/CloudTableSyncService.ets:672,678` `setAudioWifiOnlyEnabled` / `setAutoUploadImportedEnabled`；同时存在 `void` 与 `boolean` 返回不一致（`setCloudSyncEnabled` / `setResumeSyncOnLogin` / `setSyncAccountId` 返回 boolean，其余 void）。
- **隐式过滤**：`common/SongCollections.ets:16` `songsForIds` 通过回调隐式过滤屏蔽歌曲 → `unblockedSongsForIds` 或去掉隐式过滤；`common/library/LibraryData.ets:18` `filterSongs` 也隐式按 `blockedIds` 过滤，建议显式命名/注释。
- **云端音频三类产物命名混淆**：`service/LibraryStorageService.ets:71-72` `cloudLibraryAudioDir`（`files/cloud_library`）vs `legacyCloudAudioDir`（`cache/cloud_audio`）；`service/storage/CloudAudioStore.ets:43,52,67` `removeUploadedAudioCopy` / `removeRestoredAudioCopy` / `removeLegacyCloudAudioCache` → 建议注明或改 `cloudUploadStaging` / `cloudLibraryDownload` / `legacyCloudAudioCache`。
- **陈旧注释**：`service/LibraryStorageService.ets:445` `isUuid` 注释还写“旧版歌曲 ID 为路径哈希”，实际唯一用途是歌单 ID 迁移（`PlaylistController.ets:453`）。

---

## 4. 模块 / 文件 / struct 命名（P3）

| 位置 | 现名 → 建议 | 依据 |
|---|---|---|
| `entry/src/main/ets/service/nas/NasImportCore.ets` | 类 `NasImportCore` → `NasImportSession` | 只保存共享会话状态、错误映射与 toast，不含导入流程（`:78-148`） |
| `entry/src/main/ets/service/nas/NasImportController.ets:55` 及 `NasImportCore.ets` 中 `NasImportHost` / `NasImportUiState` / `NasImportPhase` / `NasImportView` | `NasImport*` 家族（可选大改）→ `NasTab*` / `NasLibrary*` 或拆分 | 实际管理连接 CRUD、协议选择、发现候选、浏览、下载、导入；`viewmodel/hosts/LibraryHosts.ets` 的 `nasImport` 键、`PlayerViewModel.ets:507` `nasImportController` 也受影响；R1 面很大，仅记录 |
| `entry/src/main/ets/common/ContentFingerprint.ets:1-4` | 文件改 `FingerprintConstants.ets`，或把 `ContentFingerprint` 类移入此文件 | 文件只导出 `FINGERPRINT_VERSION` / `CONTENT_HASH_PREFIX`；类 `ContentFingerprint` 在 `service/MusicFolderService.ets:24-28` |
| `entry/src/main/ets/common/Timing.ets` | 按域拆分（`CloudSyncTiming` / `UiTiming` 等） | 混合 toast、云同步、标签动画、布局、文件夹同步、搜索超时 |
| `entry/src/main/ets/common/SafeTask.ets:14-27` | → `BackgroundFailure.ets` | 只提供 `noteFailure` / `settleBackground` |
| `entry/src/main/ets/common/MatchScoring.ets` | → `LyricsMatchScoring.ets` | 仅歌词来源匹配打分 |
| `entry/src/main/ets/common/MissingSongs.ets` | → `MissingSongPolicy.ets` | 仅 `isMassMissing` |
| `entry/src/main/ets/common/SongCollections.ets` | → `SongFiltering.ets` | 屏蔽过滤与按 id 取歌 |
| `entry/src/main/ets/common/DisplaySize.ets:12-14` | `COMPACT_HEIGHT_VP` / `COMPACT_SCREEN_HEIGHT_VP` → `PLAYER_COMPACT_HEIGHT_VP` / `SCREEN_COMPACT_HEIGHT_VP` | 480 / 520 两个相似阈值被不同模块使用（`PlayerPage.ets:233`、`Index.ets:682`、`LyricsPage.ets:486`、`WindowMetrics.ets:18`） |
| `entry/src/main/ets/common/HashUtil.ets:6-33` | 拆出 widget hash helper | 混 FNV-1a 哈希与 `formCardHash` |
| `entry/src/main/ets/common/NasPath.ets:14,80` | 去重包装 | 重声明 `normalizeRemotePath`（包装 `RemotePath.ets`）、`guessAudioExtension`（包装 `AudioFormats.ets`） |
| `entry/src/main/ets/service/SongFileInfoService.ets:107-115` | 去重包装 | 包装 `FolderPath.fileNameOf` / `fileExtension` |
| `entry/src/main/ets/service/MusicFolderService.ets:388-414` | 去重包装 | `dedupKey` / `displayUserPath` / `ensureTrailingSlash` / `folderName` 包装 `PathKey` / `FolderPath` |
| `entry/src/main/ets/service/MusicFolderService.ets:293-337` | `fingerprintLocal` 与 `service/fingerprint/FingerprintTask.ets:11-62` 重复 | 两份同采样/编码的指纹实现；可合并或保一份回退 |
| `entry/src/main/ets/viewmodel/controllers/MusicFolderRegistry.ets:26` | `MusicFolderRegistry` → `MusicFolderListController` 或拆分 | 还负责权限/选择/迁移/删除歌曲 |
| `entry/src/main/ets/viewmodel/controllers/PlaylistPickerController.ets:29` | 拆分 `PlaylistNameController` 或改名 | 还持有新建/重命名歌单输入状态（`playlistNameDraft` / `renamingPlaylistId` / `playlistNameParent`） |
| `entry/src/main/ets/viewmodel/controllers/CloudBadgeSnapshot.ets:24` | → `CloudBadgeController` | 计算并回写 badge 状态，不只是快照 |
| `entry/src/main/ets/pages/index/sheets/SortSheet.ets:7` | `SortSheet` → `SongSortSheet` | 只是歌曲排序适配层（另有 `PlaylistSortSheet` / `SortOptionsSheet`） |
| `entry/src/main/ets/pages/settings/SettingsPageController.ets:12` | → `SettingsPanelController` | 仅持 `SettingsPanel` 枚举状态 |
| `entry/src/main/ets/components/library/LibraryHeader.ets:15` vs `pages/index/components/LibraryHeaderView.ets:29` | 内层组件 → `LibraryHeaderBar` | 两个不同组件近似同名 |
| `entry/src/main/ets/widget/pages/MusicCard.ets:28` | struct `MusicCard` → `MusicSquareCard` | 与 `MusicPlayerCard` / `MusicCompactCard` / `MusicTransportCard` 并列；改文件需同步 `form_config.json` 的 `src`，保留 form `name` |
| `entry/src/main/ets/viewmodel/controllers/LyricsOnlineSearch.ets:24` | 字段 `saveService` → `saveAsLyricsService` | 字段名过泛，且直接 `new OnlineLyricsService()` |
| `entry/src/main/ets/service/audio/PlaybackSessionBinder.ets:45` | → `AvSessionController` 或拆出 `FormCardSync` | 还负责 form-card 快照/歌词推送（`:404-410`） |
| `entry/src/main/ets/components/library/PlaylistSongEditor.ets:24` | 私有类 `NightSeaPickerRow` → `PlaylistPickerRow` | 残留 `NightSea*` 前缀（前一轮已把 `NightSeaPlaylistSummary` 改为 `PlaylistSummary`） |
| `entry/src/main/ets/common/library/LibraryData.ets:196` | 私有类 `NightSeaSongGroupSortEntry` → `SongGroupSortEntry` | 同上 |

---

## 5. 死代码 / 测试专用 / 别名 / 重复实现 / 兼容 re-export

### 5.1 死导出（生产 0 引用）

> 状态（2026-12-20）：已完成（P1，commit `135185d`），以下 3 个死导出已删除。

| 位置 | 符号 | 说明 |
|---|---|---|
| `entry/src/main/ets/service/dlna/DlnaDidlRules.ets:185` | `dlnaControlUrlValid(url)` | 是 `isValidDlnaDescriptionUrl` 的单行别名，且名字称 “control URL” 但校验的是 description URL |
| `entry/src/main/ets/service/nas/NasStreamRules.ets:22` | `isSmbConnectionFor(connectionId, connections, ...)` | 0 调用（对等的 `isSelfSignedTlsFor` 有使用） |
| `entry/src/main/ets/common/SmbRules.ets:42` | `isSmbProtocol(protocol)` | 与 `isSmbConnection(connection)`(:46) 重复，0 调用 |

### 5.2 仅测试使用（可删除或标为测试辅助）

> 状态（2026-12-20）：已完成（P1，commit `135185d`），以下符号已删除，受影响单测已改走现有正式 API（`resolveConnectionPort`、`parseQqLyricBundle`、`stripLyricsAuxSections`、`lyricLineWithAux`）。

| 位置 | 符号 |
|---|---|
| `entry/src/main/ets/model/NasConnection.ets:17` | `resolveWebDavPort`（生产用 `resolveConnectionPort`） |
| `entry/src/main/ets/common/QqLyricsApi.ets:416,421,426` | `parseQqLyricText` / `parseQqLyricTranslation` / `parseQqLyricRomaji`（`parseQqLyricBundle` 的投影） |
| `entry/src/main/ets/model/Lyrics.ets:473,478,508` | `stripLyricsTranslation` / `stripLyricsRomaji` / `lyricLineWithTranslation` |
| `entry/src/main/ets/viewmodel/controllers/LyricsRules.ets:141` | `lyricsOffsetOf` |

### 5.3 单行转发 / 重复实现

> 状态（2026-12-20）：前两项已完成（P1，commit `135185d`）：`LibraryStorageService.newUuid/isUuid/newSongId` 与 `CloudMemberCoverStore.uploadPlaylistMembersNow`（连同 `CloudTableApi.uploadPlaylistMembersNow` 薄包装与 `PlaylistController` 调用点）已删除；其余项未动。`LibraryStorageService.isUuid` 的陈旧注释随包装一并移除。

- `entry/src/main/ets/service/LibraryStorageService.ets:440,445,450`：`newUuid` / `isUuid` / `newSongId` 重复 `common/IdUtil.ets`（`generateUuid` / `isUuidFormat` / `generateSongId`）；可直接调用 `IdUtil`。
- `entry/src/main/ets/service/cloud/CloudMemberCoverStore.ets:34`：`uploadPlaylistMembersNow` 仅转发 `applyPlaylistMembers`，调用方 `CloudTableApi.ets:137` 可直调。
- `entry/src/main/ets/service/cloud/CloudSongFileStore.ets:20` `uploadSongFilesNow` 与 `service/cloud/CloudUploadStore.ets:61,96,127` `forceUpload*`：实际只重写本地 RDB 行，云端传输靠后续 sync/RDB 变更日志；建议改名 `apply*` / `write*Local`，或让 `*Now` 真正触发 `syncNow`。
- `entry/src/main/ets/service/CloudTableSyncService.ets:622-654,1430-1452`：`ensure*Table` / `queue*` / `loadOwnedSongKeys` / `saveOwnedSongKeys` 等薄包装直接转发 `tableSetup` / `uploadQueue` / `configStore`。
- `entry/src/main/ets/service/MusicFolderService.ets:388-414`、`common/FileUtil.ets:32`（`removeFileQuiet` 包装 `removeFile(path,false)`，便利方法可保留）、`common/IdUtil.ets:15`（`generateSongId` 是 UUID 别名）——按需收编。
- `entry/src/main/ets/viewmodel/PlayerViewModel.ets` 的 host 门面方法（`shareSong` / `saveSongAs` / `createContinuationSnapshot` / `applyContinuation` / `setPlayMode` / `cyclePlayMode` / `setPlaybackSpeed` / `setVolumeBalance` 等）是刻意保留的对外门面，不是误命名，勿随手改。

### 5.4 兼容 re-export（调用方改完后可删）

> 状态（2026-12-20）：已完成（P1，commit `135185d`），调用方已迁移导入，以下 5 处 re-export 已删除。

| 位置 | 重导出 |
|---|---|
| `entry/src/main/ets/service/LibraryStorageService.ets:37-38` | `LyricsSource`（注释“保持既有导入路径”，实际类型在 `service/storage/LyricsSource.ets`） |
| `entry/src/main/ets/service/cloud/CloudTableDefinitions.ets:3-7` | SchemaSql 常量 |
| `entry/src/main/ets/service/nas/NasImportController.ets:46` | `NasImportHost` / `NasImportPhase` / `NasImportView`（来自 `NasImportCore`） |
| `entry/src/main/ets/viewmodel/controllers/CloudLibraryController.ets:50` | `CloudLibraryHost` |
| `entry/src/main/ets/viewmodel/controllers/LyricsController.ets:22` | `LyricsHost` |

---

## 6. 后续改名执行建议

1. **分批推进**：
   1. R0：清理 5.1 死导出、5.2 仅测试符号、5.4 兼容 re-export（先改调用方导入）。
   2. 私有 / 内部 helper：`MusicFolderRegistry.loadMusicFolderUris`、`PlayerViewModel` 私有方法、变量名 `cache`、`PLAYER_CACHE_STATE` 等。
   3. 公开 API / 文件 / struct：第 2 节 P1 改名（按文件分组，同步单测与文档）。
   4. **WebDAV 跨协议批次**：1.1 标识符 + 1.5 单测名 + 1.4 注释漂移（`smbNativeErrorToWebDav`、`startAdd*`、发现 UI 泛名、`WebDavDiscoveryListener` 回调、`webdav` 单测名）。
   5. 日志 tag（`Cache`→`Storage`、`SongInfo`→`SongFileInfo`）与 MusicFolder 字段/回调前缀（3.2）。
   6. i18n 资源键批次（1.3）：单列变更，旧 key 保留一版，同步 `Toast提示文案清单.md` 与 `NasErrorMapping` 返回 key。
2. **每批步骤**：符号全局 `grep` 调用点 → 改代码/单测 → `devecocli check arkts` → `devecocli check lint` → `scripts/gate.ps1` → 单测。
3. **禁改（R3）**：`docs/naming-compatibility.md §2` 列出的全部持久化 / 跨设备 / 外部标识，以及：
   - `onlineOnly`（接续快照序列化字段）
   - `webdav://` 逻辑来源前缀、`nightsea.webdav.` 密码别名前缀、`webdav` / `webdav-tab` 运行期缓存目录名
   - 协议值 `webdav` / `smb` / `dlna`、`v1:` 内容指纹格式、`meta:` 歌曲键前缀
   - 数据库/表/列名、Preferences key、资源 key 的旧值（资源 key 改名须按 1.3 做兼容过渡）
4. **与老版本兼容清理的关系**：`adoptLegacySchema`、`migrateLegacySongsTable`、`PlayLists` 迁移、`v1:`/`meta:` 等兼容逻辑可先改名（纯代码），但**删除逻辑**必须确认最低支持版本、备份数据并准备老版本数据包验证后再做。

---

## 7. 分阶段修改计划（按风险与工作量）

> 依据本文档 §1–§6。每个阶段/子批独立 commit；行号会漂移，动手前先 `grep` 符号的全部引用（含测试、host、接口、注释、配置）。
> 硬约束：`docs/naming-compatibility.md §2` 的持久化 / 跨设备 / 外部标识（数据库/表/列名、Preferences key、`onlineOnly`、`webdav://`、`nightsea.webdav.`、`webdav`/`webdav-tab` 目录、协议值、`v1:`/`meta:`、资源 key 旧值、Widget form `name`、通知 ID、卡片 RPC 命令等）**绝不改**（R3）。
> 工作量口径：**S** ≤10 文件 / 1 次提交；**M** 10–30 文件 / 2–4 次提交；**L** >30 文件或跨发布节奏。

### 7.1 阶段总览

| 阶段 | 内容 | 风险 | 工作量 | 前置 / 说明 |
|---|---|---|---|---|
| P0 | 基线固化：提交/快照现有未提交重构改动、记录 gate + 全量单测基线、批次约定 | 低 | S | 必须最先 |
| P1 | R0 清理：死导出、仅测试符号、兼容 re-export、重复包装、私有类前缀、日志 tag | 极低 | S（约 15 项 / <20 文件） | 依赖 P0 |
| P2 | 私有/内部方法、变量名（`cache`）、运行期状态命名 | 低 | M（约 15 项 / 15–20 文件） | P1 后 |
| P3 | WebDAV 跨协议命名（§1.1 标识符、§1.5 单测、§1.4 注释、`defaultWebDavPort` 边界；不含 §1.3 资源键） | 低–中 | M（约 10 组 / 10+ 文件 + 测试） | P1/P2 后 |
| P4 | 公开 API 语义化改名（P4a schema/storage → P4b cloud core → P4c controllers → P4d PlayerViewModel/services/pages → P4e 可选大字段） | 中 | M（5 子批，每批 1–8 文件） | 依赖 P2/P3 |
| P5 | 历史词根与约定统一（P5a Online 集群 → P5c 导航/setter/过滤/云音频命名 → P5b MusicFolder 字段/回调前缀 → P5d Blocklist/Blocked 术语决策） | 中 | M–L（4 子批） | P5b/P5d 可延后 |
| P6 | 模块/文件/struct 改名（P6a 纯改名 → P6b 包装/指纹重复合并 → P6c Widget `MusicCard`→`MusicSquareCard`） | 中 | M（6a/6b）–S（6c） | 6c 需人工卡片冒烟；6d 大型拆分进 backlog |
| P7 | i18n 资源键迁移（`webdav_*`/`online_*` → `nas_*`，旧 key 过渡一版；P7a 加新键 → P7b 切代码/测试/Toast 清单 → P7c 下版本删旧键） | 中–高 | L（约 80+ key×2 语言 + 20+ 文件 + 测试/清单） | 独立发布节奏，最后做 |
| B1 | 兼容清理：无数据迁移的低风险项 | 低–中 | S–M | 需最低支持版本确认 + 备份 |
| B2 | 兼容清理：旧格式读取项 | 中 | M | B1 后，逐项确认旧数据已被覆盖 |
| B3 | 兼容清理：SQLite/Prefs/统计/屏蔽/收藏/云表迁移 | 高 | L | 最后做，老版本数据包升级验证 |
| C | 加固：`meta:*`→`v1:*` rekey 设计、测试缺口补齐、`CloudLibraryMerge` `v1:` 前瞻 | 中 | M | 独立设计任务，不进入清理 |

### 7.2 P0 — 基线固化（前置，必须最先做）

- 当前工作区相对 git HEAD 已有大量未提交的上一轮改名/重构改动（属于基线）。任何清理前先由用户/仓库流程**提交基线或建立备份分支/tag**（如 `git branch backup/pre-cleanup` 或基线 commit），否则无法按阶段回滚。
- 跑基线并把结果记录到 `.ai/evidence/` 与 `.ai/state.md`：
  - `scripts/gate.ps1`（PATH 上的 `devecocli` 1.3.4；经 cmd 重定向到日志，退出码 0，check arkts / lint / build / encoding / invalidation / schema / silent catch / V1-V2 全过）。
  - 全量单测（**以 `test_result.txt` 的 Failure/Error = 0 为准，不能只看退出码**）：
    ```powershell
    $env:DEVECO_SDK_HOME='C:\Program Files\Huawei\DevEco Studio\sdk'
    & 'C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat' --mode module -p module=entry@default -p product=default -p buildMode=debug test
    ```
- 批次约定：Track A 与 Track B 不混提交；每批提交前 `git status --porcelain` 确认只含本批文件；每批在 `.ai/state.md` 追加一行（改动、`check arkts`/lint/gate/单测结果、证据日志名）；仅涉及 UI 的批次（P6c、P7）先问用户做人工验收/是否允许自动化。
- 每批统一「**标准门禁**」：
  1. `devecocli check arkts <改动文件...>` → 0 errors；
  2. `devecocli check lint --incremental` → Errors 0（若新增未跟踪文件，`--incremental` 可能漏检，改用全量 `check lint --format json` 过滤，见 `.ai/lessons.md`）；
  3. `scripts/gate.ps1` → exit 0（日志 `.ai/evidence/gate-<batch>.log`）；
  4. 全量单测 → `test_result.txt` Failure 0 / Error 0（日志 `.ai/evidence/unit-<batch>.log`）；
  5. `grep` 旧符号残留 = 0（历史文档/映射表除外）。

### 7.3 P1 — R0 清理（风险极低，工作量 S）

> 状态（2026-12-20）：已完成，commit `135185d`；执行记录与偏差见 §7.16。

按 §5 执行，一次提交或 3 个小提交：

1. 删除死导出（先 `grep` 确认 0 引用）：`service/dlna/DlnaDidlRules.ets:185 dlnaControlUrlValid`、`service/nas/NasStreamRules.ets:22 isSmbConnectionFor`、`common/SmbRules.ets:42 isSmbProtocol`；如有对应单测断言一并删除。
2. 处理仅测试使用的符号（§5.2）：`model/NasConnection.ets:17 resolveWebDavPort`（单测改用 `resolveConnectionPort` 后删除或标测试辅助）；`QqLyricsApi.parseQqLyricText/Translation/Romaji`（测试改调 `parseQqLyricBundle`）；`model/Lyrics.ets:473,478,508` 三个函数；`LyricsRules.ets:141 lyricsOffsetOf`。
3. 兼容 re-export（§5.4）：`LibraryStorageService.ets:37-38`（`LyricsSource`）、`CloudTableDefinitions.ets:3-7`（SchemaSql 常量）、`NasImportController.ets:46`（`NasImportHost/Phase/View`）、`CloudLibraryController.ets:50`（`CloudLibraryHost`）、`LyricsController.ets:22`（`LyricsHost`）：先改调用方导入到定义文件，再删 re-export。
4. 重复包装（§5.3）：`LibraryStorageService.newUuid/isUuid/newSongId` → 调用方改用 `common/IdUtil.ets`（`PlaylistController.ets:453` 改调 `isUuidFormat` 后删 `isUuid`）；`CloudMemberCoverStore.ets:34 uploadPlaylistMembersNow` → 调用方（`CloudTableApi.ets:137`）直调 `applyPlaylistMembers` 后删。
5. 私有类前缀：`PlaylistSongEditor.ets:24 NightSeaPickerRow → PlaylistPickerRow`；`LibraryData.ets:196 NightSeaSongGroupSortEntry → SongGroupSortEntry`。
6. 日志 tag（§3.4 前半）：`RdbUtils.ets:6,22,38,54` 默认 `'Cache'` → `'Storage'`；storage 仓库调用点 `BlockedRepository/PlaylistRepository/PlayStatsRepository/SongRepository` 的 `'Cache'` → `'Storage'`；`SongFileInfoService.ets:99` `'SongInfo'` → `'SongFileInfo'`。

### 7.4 P2 — 私有/内部方法与变量名（低风险，工作量 M）

> 状态（2026-12-20）：已完成，commit `f63bb3a`（内部/私有方法与 host 回调键）、`4f50095`（运行期状态与 `cache` 变量）；执行记录与偏差见 §7.16。

拆 2–3 个提交：

1. 私有/单调用方方法改名（不改 public 门面）：
   - `NightSeaDatabase.ets` 私有：`adoptLegacySchema → runV1BaselineMigrations`、`migrateLegacySongsTable → archiveLegacySongsTable`、`rebuildSongCoversIfNeeded` 拆出私有 `dropLegacyCoversTable`（逻辑等价，仅拆无条件 DROP covers）。
   - `MusicFolderRegistry.ets:161 loadMusicFolderUris → loadAndMigrateMusicFolderUris`；`CloudSyncConfigStore.ets:56 load → loadAndReconcileCache`（同步 `CloudTableSyncService.ets:314`）；`PlayStatsController.ets:31 load → loadAndMigrate`。
   - `PlayerViewModel.ets` 私有：`loadLibraryState → initializeLibraryState`、`downloadCloudOnlySong → downloadCloudSongAndPlay`、`syncCoverAfterForeground → detectBackgroundCoverChanges`、`selectHighlightedSongIfNeeded → selectFirstVisibleSongIfNeeded`、`handleCloudSyncDisabled → clearCurrentCloudOnlySongOnSyncDisabled`（同步 host 回调键）。
   - `CloudUploadJournal.ets:122/162` 与 `CloudAudioController.ets:583/588` 包装：`recoverPendingUploads → cleanupAbandonedUploads`、`reconcileOrphanArtifacts → deleteOrphanCloudArtifactsOnce`；`CloudCoverController.ets:215 buildCoverRows → prepareCoverRowsAndFiles`；`CloudTableSyncService.ets:1126/1515 repairStaleDeleteLogs → deleteStaleDeleteLogRows`、`handleProgress → onSyncProgress`；`CloudContinuationLoader.ets:60 ensureContinuationSongEntry → getOrInsertContinuationSongEntry`（含 `CloudLibraryController.ets:764` 透传）。
2. 运行期状态与变量名：
   - `PlayerViewModel.ets:121-127,1101,2340-2345`：`NightSeaPlayerRuntimeState → PlayerRuntimeState`、`PLAYER_CACHE_STATE → PLAYER_RUNTIME_STATE`、`accountCacheValid → accountStateValid`。
   - 变量/参数 `cache` → `storage`/`settings`/`songs`/`playlists`（§3.4 清单：`PlayerViewModel.ets:422`、`CloudContinuationLoader.ets:20`、`CloudLibraryReconciler.ets:21`、`CloudPlaylistMerger.ets:13`、`TrackNumberController.ets:19`、`SongShareExportController.ets:21`、`MusicFolderAutoSyncScheduler.ets:28`、`MusicFolderRegistry.ets:27`、`PlaybackPreferencesController.ets:56`、`LibrarySortStorage.ets`、`LibraryTabStorage.ets`）；`Lyrics*` 中真实的 `cache: LyricsCacheAccess` 保留。

### 7.5 P3 — WebDAV 跨协议命名批次（风险低–中，工作量 M）

按 §1.1 / §1.4 / §1.5（先不做 §1.3 资源键）：

1. 标识符改名：
   - `service/smb/SmbClient.ets:20,63 smbNativeErrorToWebDav → smbNativeErrorToNas`。
   - `NasImportController.ets`：`startAdd → startAddWebDav`、`startAddFromDiscovery → startAddWebDavFromDiscovery`、`takePendingDiscoveryCandidate → takePendingWebDavDiscoveryCandidate`、字段 `pendingDiscoveryCandidate → pendingWebDavDiscoveryCandidate`（连同所有重置点）；同步 `NasProtocolChooserView.ets:203`、`NasConnectionFormView.ets:81`。
   - `NasDiscoveryMenu.ets:45-47` WebDAV 专用 props `scanning/candidates/onPick → webdavScanning/webdavCandidates/onPickWebDav`，同步 `NasProtocolChooserView.ets:266-270` 与内部引用。
   - `NasProtocolChooserView.ets`：`discoveryScanning/discoveryCandidates/discoveryService/listener/pickDiscoveredCandidate → webdavDiscovery* / webdavListener / pickWebDavCandidate`。
   - `NasConnectionFormView.ets`：局部 `candidate → webdavCandidate`、`applyDiscovered → applyDiscoveredWebDav`。
   - `WebDavDiscoveryService.ets`：监听器回调 `onDiscoveryCandidates/onDiscoveryScanning/onDiscoveryUnavailable → onWebDavCandidates/onWebDavScanning/onWebDavUnavailable`；同步 `NasProtocolChooserView.ets:58-73,157-161,183-187` 与测试。
2. 边界项：`NasConnection.ets` 新增通用 `DEFAULT_REMOTE_HTTP_PORT`/`DEFAULT_REMOTE_HTTPS_PORT`（或 `defaultHttpPort`）供 `defaultConnectionPort`/`NasPath.nasConnectionSubtitle` 使用；`defaultWebDavPort` 保留给 WebDAV 专用逻辑与测试；`resolveWebDavPort` 在 P1 处理。
3. 单测命名：`NasImportRules.test.ets:38,56`、`NasDedup.test.ets:58`、`DlnaRules.test.ets:355`、`DiscoveryOrderRules.test.ets:12`；`WebDavUploadResilienceRules.test.ets` 拆出 `NasUploadRetryRules.test.ets`（在 `List.test.ets` 注册，原文件保留 WebDAV 专用用例）。
4. 注释漂移（§1.4 全部列点）：跨协议 NAS 注释改为“NAS（WebDAV/SMB/DLNA）”；`SmbRules.ets:113` 等合理引用保留。

验收：标准门禁 + `grep -in "webdav"` 复核剩余命中均为 §1.6 专用项或 R3 字面量。

### 7.6 P4 — 公开 API 语义化改名（风险中，工作量 M，分 5 子批）

按 §2 全表按模块拆；先 `grep` 调用点 → 改定义/调用/单测/host 接口 → 标准门禁；只改名、不改行为与持久化 key：

- **P4a schema/storage**（S）：`NightSeaDatabase` 3 项若 P2 未做则做；无其他项时可跳过并记录。
- **P4b cloud core**（M，约 8 文件）：`CloudSyncConfigStore.load`（若 P2 未做）、`CloudTableSyncService` 4 项、`CloudTableSetup.ensure*Table → register*Table`（6 个）、`CloudTableRegistry.ensurePlaylistsSchema → migratePlaylistsSchema` 与 `registerCore → registerPlaylistAndSongMetaTables`、`CloudLyricsSyncService.queueSave/queueClear → saveDetached/clearDetached`（同步 `LyricsCloudGateway`/`LyricsCloudGatewayImpl`/`LyricsCloudSyncBridge`）、`CloudUploadJournal` 2 项（若 P2 未做）、`CloudLibraryController` 3 个 `pull*/refresh* → sync*AndReload*`。
- **P4c controllers**（M，约 7 文件）：`PlayStatsController.load`（若 P2 未做）、`PlaylistController` 4 项（`loadPlaylistMemberships → loadAndBackfillMemberships`、`forceUploadLocalData → forceUploadLocalTables`、`rebuildPlaylistSongIds → rebuildAndPersistPlaylistSongIds`、`ensureFavoritesPlaylist → ensureAndNormalizeFavoritesPlaylist`）、`BlocklistController` 2 项（`loadBlockedStates → loadAndReconcileBlockedStates`、`reloadBlockedStatesFromCloud → syncBlockedStatesWithCloud`）、`LyricsController.ensureLyricsForSave → prepareLyricsForSave`、`ImportController` 2 项（`enqueueExternalImport → enqueueAndStartExternalImport`、`updateSongContentHash` 改名/参数名）、`PlaylistPickerController` 2 个查询、`MusicFolderService.isSourceMissing → probeSourceMissing`、`CloudCoverController.clear/flush → resetQueueAndPendingUpdates/flushPendingCoverPaths`。
- **P4d PlayerViewModel/services/pages**（M，约 10 文件）：`PlayerViewModel` 公开方法（`clearCache → resetAndRebuildCaches`、`ensureNotificationPermission* → requestNotificationPermission*`、`setUIContext/attachUI` 合并或改名、`next/previousTrack/previous → nextTrack/previousOrRestart/previousTrack` 与 `PlaybackNavigator` 同步）；`FormCardService.sync → publishPlaybackStateToWidgets`、`refreshDefaultCover → applyDefaultCoverAndPush`；`AudioService.stop → unloadAndReleasePlayer`（可选，保留公开 `stop` 薄门面时仅内部改名）；`pages/Index.ets` 的 `onCloudSyncStatusChanged → onCloudBadgeChanged`；`IndexSheetRouter.closeSettings`、`IndexSheetPresenter.closeAllSheets`、`SongActionController` 3 项、`SettingsCloudController.syncManually/toggle`（只改本类 `toggle`，勿批量改其他类同名方法）、`IndexManageController.enterManageFromGroup`、`ImportSyncNotificationService.prepare/readEnabledSync`。
- **P4e 可选大改**（单独提交/可延后）：`PlayerViewModel.nasBrowseController/nasImportController` 字段（约 95 引用）→ `nasLibraryController`/`nasTabController` 与 `onNasImporterViewChanged → onNasBrowseViewChanged`。

### 7.7 P5 — 历史词根 / 约定统一（风险中，工作量 M–L，拆 4 子批）

- **P5a Online 集群**（§3.1，低–中，S–M）：`PlayerViewModel.ets` 的 `buildOnlinePlaybackCache/Audio → buildNasPlaybackCache/Audio`、`playNasOnline/playNasOnlineAll → playNasQueue/playNasAll`、局部 `wasOnline/onlineIndex/onlineSongs`；同步 `NasPlaybackController.ets:72,87,91`、`IndexBrowseController.ets:541,587`、`NasPlaybackController.test.ets` 的 `OnlineState/OnlineAudioState`；`NasLyricsMemory.ets:1,34 ONLINE_LYRICS_CAPACITY → NAS_LYRICS_CAPACITY`；`LyricsLocalFiles.ets:51-56 onlineContent → nasLyricsContent`；可选 `NasOnlineMetadataController` 家族 → `NasStreamMetadata*`（单独 commit 或延后）；`ContinuationSnapshot.onlineOnly` **不改**。
- **P5c 约定小项**（§3.5，中，M）：配置 setter 对齐（`CloudSyncConfigStore.setAudioWifiOnly/setAutoUploadImported` 与 `CloudTableSyncService.setAudioWifiOnlyEnabled/setAutoUploadImportedEnabled` 统一命名/返回语义）；`SongCollections.songsForIds` / `LibraryData.filterSongs` 过滤语义显式化（`unblockedSongsForIds`、显式 blocked 参数名或注释）；云端音频命名（`LibraryStorageService` 的 `cloudLibraryAudioDir/legacyCloudAudioDir` 与 `CloudAudioStore` 的 `removeUploadedAudioCopy/removeRestoredAudioCopy/removeLegacyCloudAudioCache` 对齐语义，注意同步 `AudioFileAccess/CloudAudioFileAccess/AudioFileAccess` 两层接口）。
- **P5b MusicFolder 字段/回调前缀**（§3.2，中高，L，可延后）：`PlayerViewModel` 的 `folderSyncing/folderAutoSyncing/folderSyncUri/folderSync*`、host 键 `folderSync/folderRegistry/folderAutoSync`（`LibraryHosts/PlayerHosts`）、`SettingsSheets/SettingsSections` 引用、`removeSongsForFolderSync`（`LibraryHosts/LibraryMutationController/MusicFolderSyncController`）统一 `musicFolderSync*/musicFolderAutoSync*/musicFolderRegistry`；只改内存字段/回调名，不改持久化 key（如 `autoSyncFolderKeys`）。
- **P5d Blocklist/Blocked 统一**（§3.5，L，默认暂缓）：先由用户决定统一术语（`Blocklist*` 或 `Blocked*`）再拆批，不与其他阶段混做。

### 7.8 P6 — 模块 / 文件 / struct 改名（风险中，工作量 M；大拆分进 backlog）

- **P6a 纯文件/类/struct 改名**（M，独立提交）：
  - `service/nas/NasImportCore.ets` 类 `NasImportCore → NasImportSession`（文件名可同步改，更新 imports）。
  - `common/ContentFingerprint.ets`：把 `service/MusicFolderService.ets:24-28` 的 `ContentFingerprint` 类移入该文件（或文件改名 `FingerprintConstants.ets`，二选一，推荐移类）。
  - `common/Timing.ets` 按域拆分（`CloudSyncTiming`/`UiTiming` 等，单独 commit，注意更新全部导入）。
  - `common/SafeTask.ets → BackgroundFailure.ets`、`MatchScoring.ets → LyricsMatchScoring.ets`、`MissingSongs.ets → MissingSongPolicy.ets`、`SongCollections.ets → SongFiltering.ets`、`HashUtil.ets` 拆 widget hash helper、`DisplaySize` 常量改 `PLAYER_COMPACT_HEIGHT_VP`/`SCREEN_COMPACT_HEIGHT_VP`。
  - 控制器/组件/struct：`MusicFolderRegistry → MusicFolderListController`、`CloudBadgeSnapshot → CloudBadgeController`、`SettingsPageController → SettingsPanelController`、`SortSheet → SongSortSheet`、`LibraryHeader → LibraryHeaderBar`、`LyricsOnlineSearch.saveService → saveAsLyricsService`。
- **P6b 包装与重复实现合并**（M）：
  - `MusicFolderService.fingerprintLocal` 与 `service/fingerprint/FingerprintTask.ets` 重复：保留 TaskPool 实现 + 主线程回退一份，或抽共享纯函数；**必须保留 `v1:<size>:<digest>` 格式与 `FingerprintSampling.test`/`CoreContract.test`**。
  - 去重包装：`NasPath.normalizeRemotePath/guessAudioExtension`、`SongFileInfoService` 对 `FolderPath`、`MusicFolderService` 对 `PathKey/FolderPath` 的包装；保留有领域语义的包装，其余调用方改直调。
- **P6c Widget `MusicCard.ets` → `MusicSquareCard`**（S，中风险）：改文件/struct 名，同步 `form_config.json` 的 `src`，**保持 form `name` 与既有卡片实例兼容**；需 build + 人工/模拟器卡片冒烟。
- **Backlog（不在本轮执行）**：`NasImport*` 家族大改 `NasTab*`、`MusicFolderService` 拆分、`PlaybackSessionBinder` 拆分、`PlayerViewModel`/`Index` 拆分、`MusicFolderRegistry` 拆分等，另行设计评审。
- 文件改名涉及新增/移动时 lint 用全量检查（避免 `--incremental` 漏检未跟踪文件）；标准门禁。

### 7.9 P7 — i18n 资源键迁移（风险中–高，工作量 L，独立发布节奏）

按 §1.3 与 `docs/naming-compatibility.md §4.1`，拆 3 个发布批次，**不与其它阶段混做**：

1. **P7a 加新键（不改行为）**：在 `entry/src/main/resources/base/element/string.json` 与 `en_US/element/string.json` 为跨协议 `webdav_*` 和 `online_playback_*`/`nas_online_a11y` 新增 `nas_*` 对应键（同值；`webdav_unsupported` 新键文案改为通用 NAS/远端“不支持该操作/操作不支持”中英文，需产品确认）；旧 `webdav_*` 键全部保留；WebDAV 专用键不迁移（`webdav_badge`、`nas_protocol_webdav_*`、`webdav_http`、`webdav_allow_self_signed`、`webdav_self_signed_*`、`webdav_dns_failed`、`webdav_tls_failed` 等）。
2. **P7b 切换代码引用**：分批替换 `$r('app.string.webdav_*')` / `I18n.t('webdav_*')`、`NasErrorMapping.nasErrorToastKey` 返回 key、NAS UI 组件/播放提示/下载导入菜单/`Toast提示文案清单.md`，同步断言旧 key 的单测（`NasErrorMapping.test.ets`、`ContinuationNas.test.ets` 等）；旧键保留以兼容降级/回滚。
3. **P7c 下个版本删旧键**：确认无外部/回滚依赖后删除已迁移旧 `webdav_*`/`online_*` 键并更新文档。
- 验证：`check arkts`、`check lint`、`scripts/gate.ps1`、全量单测；**人工 UI 验收**（用户执行）：中/英文下 NAS 连接列表/新增编辑（WebDAV/SMB/DLNA）、错误 Toast（连接失败/鉴权/不支持）、发现菜单停止/重扫、下载导入菜单/进度、NAS 在线播放失败/流量提示，文案与旧版一致（除确认调整的 `UNSUPPORTED` 文案），切换语言即时生效。
- 回滚：P7a/P7b 各自独立 commit；P7c 之前旧键不删即可快速回退。

### 7.10 Track B：老版本兼容代码清理（条件性，按数据风险从低到高）

**入口门槛（全部满足才可开始任一项）**：用户/产品确认最低支持版本且无低于该版本的活跃用户；已备份 `nightsea.db` 与 Preferences（`music_player`、`cloud_sync`、`cloud_sync_intent`）；准备老版本数据包与升级验证路径；完成清理前检查清单（读写点 grep、单类小步、老版本数据包验证、回滚方式）逐项确认。**与 Track A 分开分支/提交。**建议先做 Track C 的测试补齐作为回归安全网。

- **B1 低风险清理**（风险低–中，S–M；逐项单独提交，每项先 `grep` 确认无读者）：
  - 旧通知清理：`service/ImportSyncNotificationService.ets:215-232 resetStaleNotification`；
  - `default_cover_v1.png` 清理：`service/DefaultCoverService.ets:11,53-74`；
  - 旧 4×4 卡片无类型记录回退：`service/FormCardService.ets:187-188`；
  - 无行为标记：`playlistTableVersion`（`CloudSyncConfigStore.ets:14,361-374`、`CloudTableSetup.ets:47,56-58`、`CloudTableDefinitions.ets:9`；保留 `CloudTableRegistry.ensurePlaylistsSchema` 列结构检查）、`LEGACY_MEASURED`（`AudioLoudnessMath.ets:41-42,62-64`，确认无展示/统计依赖后移除并更新 `AudioLoudness.test.ets`）；
  - 旧卡片快照解析/default 图回退（`FormCardService.ets:342-379,411-442`）：先升级卡片快照版本，单独提交；
  - 旧云封面非 PNG 回退（`CoverFileStore.ets:126-154`）。
  - 验收：标准门禁 + 单测；卡片/封面/通知项在模拟器确认；仍建议做旧数据包验证。
- **B2 旧格式只读清理**（中风险，M；每项独立提交并跑老版本升级验证）：
  - `\u001F` 旧分隔符（`CloudSyncConfigStore.ets:27,538-552`）——先确认 `songMetaOwnedKeys`/`pendingPlaylistDeletes` 已被逗号重写，否则保留或先加一次重写；
  - `folderUri`（`MusicFolderRegistry.ets:181-188`）、`sortNewestFirstMigrated`（`PlayerViewModel.ets:1359-1363`）、`playlistIdScheme`/`migratePlaylistIdsIfNeeded`（`PlaylistController.ets:440-468`，同时清理 `LibraryStorageService.isUuid`/`IdUtil` 旧 ID 逻辑）、`playlistCloudMigratedV2`（`CloudLibraryController.ets:822-840`）；
  - `lyricsIndex` 缺 `updatedAt` 回退（`LyricsCacheStore.ets:143-158,456-463`）；
  - 旧云音频目录回退/旧缓存清理（`CloudAudioStore.ets:66-83,101-102`、`LibraryStorageAccess.ets:109-113`、`LibraryStorageService.ets:72,98,131`、`SongCleanupService.ets:124`）；
  - 旧云端元数据缺 `folder` 默认 `Music`（`CloudLibraryMerge.ets:91`）；
  - 旧接续快照字段（`EntryAbility.ets:117-141`、`ContinuationSnapshot.ets:15-16,43-76`）：**需同时提升 `CONTINUE_SCHEMA_VERSION` 并接受拒绝旧快照**，涉及跨设备互通，单独评审/提交；
  - 首次云歌词回填（`CloudLyricsSyncService.ets:230-292`、`LyricsCloudSyncBridge.ets:119`）与 `cloudOrphanCleanupDoneV1`（`CloudUploadJournal.ets:18,78-81,162-187`）：确认所有账号至少完成过一次云歌词同步/旧孤儿已清后处理；清理本身是破坏性操作。
- **B3 高风险数据库/Prefs 迁移清理**（最后做；L；每次只清一类，先备份）：
  - `runMigrations` v2→v9 各步 / `SchemaVersion` DOWNGRADE 保护 / `adoptLegacySchema` / `migrateLegacySongsTable` / `dropLegacySongsTables` / `sizeMB→sizeBytes` / 各 `rebuild*IfNeeded`（`NightSeaDatabase.ets`、`SchemaSql.ets`、`SchemaVersion.ets`、`SchemaMigration.ets`）：确认最低版本 ≥ 9 且旧库已全部升级；必须用旧 DB 备份升级验证；
  - Preferences→RDB 迁移（`LibraryStorageService.ets:174-356`）与各 Repository 的 Preferences 读写/回退：**Repository 的 `rdbReady=false` 回退是可靠性兜底**，不能仅按迁移删除，需拆分「迁移」与「RDB 失败回退」；
  - 统计/屏蔽/收藏迁移：`PlayStatsController.ets:31-70`（`playStatsKeyedBySongKey`）、`BlocklistController.ets:74-120`（`blockedIds→blockedStates` 补齐）、`PlaylistController.ets:391-433`（收藏归一化）；
  - 云表迁移：`CloudTableRegistry.ets:105-152`（含 `:124-127` 无 `id` 列 DROP 重建的破坏性分支，建议先评估改为保护性重建而非整段删除）；`service/nas/NasConnectionSync.ets:29-45` 墓碑需所有旧客户端升级后才可评估；`NasConnection.normalizeNasConnection`/`NasConnectionStore` 旧 `port=0`/缺 `protocol` 归一化需旧连接已重写。
  - 验收：标准门禁 + 备份、旧版本数据包升级、数据不丢验证；每项先补特征测试再删代码。
- **不删**：G 类可靠性、H 类外部格式、I 类歌曲指纹兼容（`SongKey`/`meta:`/`v1:`/`contentHash`/懒补指纹/接续兜底/`blockedMetaStates` 等），保持不动。

### 7.11 Track C：后续加固（不进入清理）

- **歌曲指纹键漂移加固**（歌曲指纹/songKey 兼容风险）：设计并实现 `meta:*`→`v1:*` 的 rekey 或双读迁移（`PlayStatsController`、`LyricsCacheStore.lyricsSourcePrefs`、`PlaylistController` 成员、`CloudLibraryMerge/CloudLibraryRules/CloudLibraryController` 云行匹配与墓碑），补集成测试；评估 `CloudLibraryMerge.ets:94` 只认 `v1:` 的前瞻处理（未来 `v2:`）。涉及数据迁移，需单独设计与验证，不与命名清理混做。
- **测试缺口补齐**：`songs_legacy_*`/`sizeMB`/`durationMs→durationSec`/`playlistmembers` 迁移集成测试；`libraryRdbMigrated`/`playlistIdScheme`/`sortNewestFirstMigrated`/`folderUri`/`playlistCloudMigratedV2`/`playStatsKeyedBySongKey`/`blockedIds→states`、Blocklist 元数据兜底、`ensureSongContentHash/ensureContentHashes`、FormCard 旧快照、DefaultCover v1 清理、旧通知清理、`LEGACY_LIST_SEPARATOR`、Vorbis 旧标签。建议在 B1 之前先补这些测试。
- 文档维护：每阶段完成后在本文档对应条目标注完成/移出；`.ai/state.md` 每批记录。

### 7.12 建议执行顺序

1. **P0 基线**（必须）→ **P1**（R0，S）→ **P2**（私有，M）→ **P3**（WebDAV 跨协议，M）。
2. **P4a → P4b → P4c → P4d**（公开 API 语义化，逐模块小批 M）→ **P5a → P5c**（Online 集群与约定，M）。
3. **P6a → P6b → P6c**（文件/打包重命名与 Widget，S–M）→ **P7**（i18n，L，单独发布节奏）。
4. 大影响面项（P4e `nasBrowseController`、P5b MusicFolder 字段、P5d Blocklist/Blocked、P6 backlog）按需延后，避免一次拖垮评审。
5. **Track C 测试补齐**可与 Track A 并行准备；**Track B（B1→B2→B3）** 在最低支持版本确认后独立分支推进，最后做 B3；与 Track A 不混提交。

### 7.13 每批执行 checklist

- [ ] 先读对应章节 + `grep` 符号全部引用（含测试/host/注释/配置），确认无遗漏。
- [ ] 仅改本批范围；不改 R3 持久化字面量与行为逻辑；不顺手重构无关文件。
- [ ] 标准门禁（`check arkts`、`lint`、`scripts/gate.ps1`、全量单测 `test_result.txt` Failure/Error=0），日志存 `.ai/evidence/`。
- [ ] `grep` 确认旧名残留 0；`git status --porcelain` 只含本批文件；单独 commit（Track A/B 分开）。
- [ ] 涉及 UI/文案/Widget 的批次：列出人工验收点（看哪里 + 期望什么），由用户验证；不自动做消耗 token 的 UI 操作。
- [ ] `.ai/state.md` 追加一行结果与未完成项；更新审计文档/兼容清单完成状态。

### 7.14 验证矩阵

| 阶段类型 | 编译 / 静态 | 单测 | 人工 / 设备验证 | 证据 |
|---|---|---|---|---|
| P1–P6 纯重命名 | `devecocli check arkts <files>` + `check lint --incremental`（或全量 JSON）+ `scripts/gate.ps1`（含 build/encoding/invalidation/schema/silent catch/V1-V2） | 全量单测 `test_result.txt` Failure/Error 0 | 不需要（不改 UI/文案/行为）；P6c Widget 改名需卡片冒烟 | `.ai/evidence/gate-<batch>.log`、`unit-<batch>.log` |
| P7 i18n | `check arkts` + `gate.ps1`（资源编译）+ 全量单测 | 更新断言新 key 的用例 | 中/英文 NAS 连接、错误 Toast、发现、下载、在线播放提示、`Toast提示文案清单.md` 逐项核对 | 同上 + 人工验收记录 |
| B1 低风险兼容清理 | 标准门禁 | 相关单测 + 新增回归 | 卡片/默认封面/通知/旧数据升级冒烟 | 备份记录、旧数据包验证日志 |
| B2 旧格式清理 | 标准门禁 | 全量单测 | 老版本数据升级（歌曲/歌单/统计/屏蔽/歌词/云/接续/卡片） | 备份、升级前后数据对比 |
| B3 高风险迁移清理 | 标准门禁 | 迁移集成测试（先补） | 旧 DB + Preferences 备份恢复/升级全量验证，按清单 §5 | 备份文件、每类单独验证日志 |

### 7.15 回滚

- 每个阶段/子批独立 commit：失败用 `git revert <commit>`（不要 `reset --hard`）；基线提交之前不开始任何阶段。
- Track B 清理前先备份 `nightsea.db` 与 Preferences；迁移失败时按清单还原备份文件。
- P7 在删除旧资源键（P7c）之前保留旧键，代码层可直接 revert 到 P7a 状态回滚。

### 7.16 执行记录（P1/P2，2026-12-20）

- **基线**：HEAD `db72d41`，工作区干净；`scripts/gate.ps1` exit 0（`.ai/evidence/gate-baseline-p1p2.log`）；全量单测 723/723（`Tests run 723, Failure 0, Error 0, Pass 723`，`.ai/evidence/unit-baseline-p1p2.log`）。
- **P1（R0 清理）**：commit `135185d`（`refactor: remove dead naming leftovers and legacy wrappers (P1)`）。完成 §7.3 六类；`scripts/gate.ps1` exit 0（`.ai/evidence/gate-p1.log`）；全量单测 723/723（`.ai/evidence/unit-p1.log`）。
- **P2-A（内部/私有方法与 host 回调键）**：commit `f63bb3a`（`refactor: rename misleading internal methods (P2)`）。`gate-p2a.log` exit 0；全量单测 723/723（`.ai/evidence/unit-p2a.log`）。
- **P2-B（运行期状态与 `cache` 变量）**：commit `4f50095`（`refactor: rename runtime state and storage locals (P2)`）。`gate-p2b.log` exit 0；全量单测 723/723（`.ai/evidence/unit-p2b.log`）。
- **偏差 / 补充**：
  - `CloudTableApi.uploadPlaylistMembersNow` 薄包装与 `CloudMemberCoverStore.uploadPlaylistMembersNow` 一并删除；`PlaylistController` 直接调用 `cloudTableSyncService.tables.applyPlaylistMembers`（原 §7.3 第 4 项只列 `CloudMemberCoverStore`）。
  - `resolveWebDavPort` 删除后 `NasPath.test.ets` 改用 `resolveConnectionPort(..., PROTOCOL_WEBDAV, ...)`；`parseQqLyric*`/`stripLyrics*`/`lyricLineWithTranslation`/`lyricsOffsetOf` 的测试改走 `parseQqLyricBundle`/`stripLyricsAuxSections`/`lyricLineWithAux`/`readLrcOffset` 等现有入口（原独立分节剥离用例并入 `strips_all_aux_sections`）。
  - `CloudFileSyncService.handleProgress` 与 `CloudTableSyncService.handleProgress` 同名但属不同类，前者按计划未改（§7.4 只列后者）。
  - 保留真实缓存：`Lyrics*` 的 `cache: LyricsCacheAccess`、`NasPlaybackController.cache`、`SongFileInfoService.cache`、`PlayerViewModel` 局部 `NasPlaybackCoverCache`；`SongInfoPresenter.ets` 的局部 `cache: LibraryDataAccess` 不在 §7.4 清单内，本轮未改，留待后续批次。
  - `LibraryStorageService.isUuid` 的旧版歌曲 ID 注释随包装删除，§3.5 的陈旧注释项随之消除。
- **剩余未做**：P3–P7（含 WebDAV 跨协议批次、公开 API 语义化、Online/MusicFolder/Blocklist 约定、文件/struct、i18n 资源键）与 Track B/C，按 §7.12 后续推进。
