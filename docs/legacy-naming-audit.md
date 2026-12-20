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

> 状态（2026-12-20）：已完成（P3，commit `676b5f2`）；端口 helper 边界项见 §7.17。表中保留旧名作审计记录。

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
- 迁移要求（两阶段）：P7a 在同一版本内同步修改 `base` / `en_US` 两份 `string.json`（新增 `nas_*` 键）、所有 `$r('app.string.xxx')` 与 `I18n.t('...')`、`NasErrorMapping` 返回 key、`Toast提示文案清单.md` 并同步单测，完成后代码中不再引用旧 key；旧 `webdav_*`/`online_*` 资源定义保留一个版本用于兼容降级/回滚（同 `docs/naming-compatibility.md §4.1`）。下一版本 P7b 再删除旧资源 key 定义：不需要等所有用户升级（旧版本安装包自带资源），只需 P7a 版本在应用市场正式全量发布并稳定、全仓确认无旧 key 引用且无回滚依赖。

### 1.4 注释中的 “WebDAV 限定” 漂移（非标识符）

> 状态（2026-12-20）：已完成（P3，commit `676b5f2`）；跨协议 NAS 注释已更新，§1.6 的 WebDAV 专用引用保留。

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

> 状态（2026-12-20）：已完成（P3，commit `676b5f2`）；资源 key 断言项留待 P7。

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

> 状态（2026-12-20）：其中属于 P2 的私有/内部项已按 §7.4 改名（`adoptLegacySchema`→`runV1BaselineMigrations`、`migrateLegacySongsTable`→`archiveLegacySongsTable`、`rebuildSongCoversIfNeeded` 拆出 `dropLegacyCoversTable`、`CloudSyncConfigStore.load`→`loadAndReconcileCache`、`repairStaleDeleteLogs`→`deleteStaleDeleteLogRows`、`handleProgress`→`onSyncProgress`、`PlayStatsController.load`→`loadAndMigrate`、`MusicFolderRegistry.loadMusicFolderUris`→`loadAndMigrateMusicFolderUris`、`CloudUploadJournal` 两项、`CloudCoverController.buildCoverRows`、`CloudContinuationLoader.ensureContinuationSongEntry`、`PlayerViewModel` 私有方法与 `CloudLibraryController` 透传），表中保留旧名作审计记录；其余公开 API 项已由 P4b–P4e 完成，P5/P6 见 §7.17。详见 §7.16、§7.17。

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

> 状态（2026-12-20）：已完成（P5a，commit `c82b829`）；`ContinuationSnapshot.onlineOnly` 跨设备字段保持不改。

- `entry/src/main/ets/viewmodel/PlayerViewModel.ets:486,544,577` `buildOnlinePlaybackCache` / `buildOnlinePlaybackAudio` → `buildNasPlaybackCache` / `buildNasPlaybackAudio`
- `entry/src/main/ets/viewmodel/PlayerViewModel.ets:1985,1990` `playNasOnline` / `playNasOnlineAll` → `playNasQueue` / `playNasAll`；实现与调用：`viewmodel/controllers/NasPlaybackController.ets:72,87,91`、`pages/index/IndexBrowseController.ets:541,587`
- 局部变量：`PlayerViewModel.ets:1806` `wasOnline`、`:2074` `onlineIndex`、`:2449` `onlineSongs` → `wasNasPlayback` / `nasQueueIndex` / `nasQueueSongs`
- `entry/src/main/ets/viewmodel/controllers/NasLyricsMemory.ets:1,34` `ONLINE_LYRICS_CAPACITY` → `NAS_LYRICS_CAPACITY`
- `entry/src/main/ets/viewmodel/controllers/LyricsLocalFiles.ets:51-56` `onlineContent` → `nasLyricsContent`
- `entry/src/test/NasPlaybackController.test.ets:12-36` `OnlineState` / `OnlineAudioState` → `Nas*`
- `entry/src/main/ets/service/nas/NasOnlineMetadataController.ets:39,51,59,71` 家族 `NasOnlineMetadataTarget` / `Result` / `Host` / `Controller`：功能是 NAS 远端流元数据与内嵌封面读取（非互联网元数据）；按 `docs/naming-compatibility.md §1` “在线不再混用于 NAS 流播放”，可选改为 `NasStreamMetadata*`（引用：`pages/index/IndexBrowseController.ets:16-18,48,105-135,148-150`、`pages/index/NasLibraryAdapter.ets:8-9,15,179-210`）。前一轮文档保留此名，列为可选批次。
- `entry/src/main/ets/model/ContinuationSnapshot.ets:29` `onlineOnly`：**跨设备持久化字段，不改名**（见 `docs/naming-compatibility.md §2.4/§4.2`）。

### 3.2 MusicFolder 统一前缀只改了类型，字段/回调仍是裸 `folderSync*`

> 状态（2026-12-20）：已完成（P5b，commit `d84eb79`）；仅改内存字段/回调与 host 键，持久化 key 未变（如 `autoSyncFolderKeys`、`folderUris`）。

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

> 状态（2026-12-20）：除下方明确保留项外已完成：P4d 播放导航、P4c 陈旧注释、P5c setter/隐式过滤/云音频命名（命名对齐，返回语义与过滤行为不变）、P5d Blocklist 术语统一（commit `07b65d7`，仅代码/内存符号，R3 字符串未改）。详见 §7.17。

- **Blocklist / Blocked 混用**：`BlocklistController` / `BlocklistBatchRules` 与 `BlockedState` / `BlockedRepository` / `BlockedSongsStore` / `blockedIds` / `blockedSongs` / `isBlocked` 并存。建议先定统一术语再批量改，本轮只记录。
- **播放导航不对称**：`viewmodel/PlayerViewModel.ets:1855,1867,1891` `next` / `previousTrack` / `previous`（`previous` 是“重播当前或上一首”）→ `nextTrack` / `previousOrRestart` / `previousTrack`；同步 `viewmodel/controllers/PlaybackNavigator.ets:62,86,109` 与调用点。
- **配置 setter 漂移**：`service/cloud/CloudSyncConfigStore.ets:268,272` `setAudioWifiOnly` / `setAutoUploadImported` vs `service/CloudTableSyncService.ets:672,678` `setAudioWifiOnlyEnabled` / `setAutoUploadImportedEnabled`；同时存在 `void` 与 `boolean` 返回不一致（`setCloudSyncEnabled` / `setResumeSyncOnLogin` / `setSyncAccountId` 返回 boolean，其余 void）。
- **隐式过滤**：`common/SongCollections.ets:16` `songsForIds` 通过回调隐式过滤屏蔽歌曲 → `unblockedSongsForIds` 或去掉隐式过滤；`common/library/LibraryData.ets:18` `filterSongs` 也隐式按 `blockedIds` 过滤，建议显式命名/注释。
- **云端音频三类产物命名混淆**：`service/LibraryStorageService.ets:71-72` `cloudLibraryAudioDir`（`files/cloud_library`）vs `legacyCloudAudioDir`（`cache/cloud_audio`）；`service/storage/CloudAudioStore.ets:43,52,67` `removeUploadedAudioCopy` / `removeRestoredAudioCopy` / `removeLegacyCloudAudioCache` → 建议注明或改 `cloudUploadStaging` / `cloudLibraryDownload` / `legacyCloudAudioCache`。
- **陈旧注释**：`service/LibraryStorageService.ets:445` `isUuid` 注释还写“旧版歌曲 ID 为路径哈希”，实际唯一用途是歌单 ID 迁移（`PlaylistController.ets:453`）。

---

## 4. 模块 / 文件 / struct 命名（P3）

> 状态（2026-12-20）：P6a/P6b/P6c 已完成（commit `df3c1b7`、`d0aca93`、`d34557f`）；Backlog 服务大拆分未做，详见 §7.17。表中保留旧名作审计记录。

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

> 状态（2026-12-20）：前两项已完成（P1，commit `135185d`）：`LibraryStorageService.newUuid/isUuid/newSongId` 与 `CloudMemberCoverStore.uploadPlaylistMembersNow`（连同 `CloudTableApi.uploadPlaylistMembersNow` 薄包装与 `PlaylistController` 调用点）已删除；P6b（commit `d0aca93`）已完成 `NasPath` 与 `SongFileInfoService` 的纯转发去重与指纹共享核心；`MusicFolderService` 的 `dedupKey`/`displayUserPath`/`ensureTrailingSlash`/`folderName` 作为领域语义包装按计划保留；其余项未动。`LibraryStorageService.isUuid` 的陈旧注释随包装一并移除。

- `entry/src/main/ets/service/LibraryStorageService.ets:440,445,450`：`newUuid` / `isUuid` / `newSongId` 重复 `common/IdUtil.ets`（`generateUuid` / `isUuidFormat` / `generateSongId`）；可直接调用 `IdUtil`。
- `entry/src/main/ets/service/cloud/CloudMemberCoverStore.ets:34`：`uploadPlaylistMembersNow` 仅转发 `applyPlaylistMembers`，调用方 `CloudTableApi.ets:137` 可直调。
- `entry/src/main/ets/service/cloud/CloudSongFileStore.ets:20` `uploadSongFilesNow` 与 `service/cloud/CloudUploadStore.ets:61,96,127` `forceUpload*`：实际只重写本地 RDB 行，云端传输靠后续 sync/RDB 变更日志；建议改名 `apply*` / `write*Local`，或让 `*Now` 真正触发 `syncNow`。
- `entry/src/main/ets/service/CloudTableSyncService.ets:622-654,1430-1452`：`ensure*Table` / `queue*` / `loadOwnedSongKeys` / `saveOwnedSongKeys` 等薄包装直接转发 `tableSetup` / `uploadQueue` / `configStore`。
- `entry/src/main/ets/service/MusicFolderService.ets:388-414`、`common/FileUtil.ets:32`（`removeFileQuiet` 包装 `removeFile(path,false)`，便利方法可保留）、`common/IdUtil.ets:15`（`generateSongId` 是 UUID 别名）——按需收编。
- `entry/src/main/ets/viewmodel/PlayerViewModel.ets` 的 host 门面方法（`shareSong` / `saveSongAs` / `createContinuationSnapshot` / `applyContinuation` / `setPlayMode` / `cyclePlayMode` / `setPlaybackSpeed` / `setVolumeBalance` 等）是刻意保留的对外门面，不是误命名，勿随手改。

### 5.4 兼容 re-export（调用方改完后可删）

> 状态（2026-12-20）：已完成（P1，commit `135185d`），调用方已迁移导入，以下 5 处 re-export 已删除；P6a 文件/类改名后未新增兼容 re-export。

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
| P7 | i18n 资源键迁移（`webdav_*`/`online_*` → `nas_*`，旧 key 过渡一版；P7a 同版本加新键+切代码/测试/Toast 清单（旧键保留）→ P7b 下版本删旧键） | 中–高 | L（约 80+ key×2 语言 + 20+ 文件 + 测试/清单） | 独立发布节奏，最后做 |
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

> 状态（2026-12-20）：已完成（P3，commit `676b5f2`）；`NasUploadRetryRules.test.ets` 已拆分并在 `List.test.ets` 注册；证据见 §7.17。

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

> 状态（2026-12-20）：已完成：P4b `3ce340a`、P4c `a266dc4`、P4d `33b5a92`、P4e `6603602`；P4a 已由 P2 覆盖，无额外改动；详见 §7.17。

按 §2 全表按模块拆；先 `grep` 调用点 → 改定义/调用/单测/host 接口 → 标准门禁；只改名、不改行为与持久化 key：

- **P4a schema/storage**（S）：`NightSeaDatabase` 3 项若 P2 未做则做；无其他项时可跳过并记录。
- **P4b cloud core**（M，约 8 文件）：`CloudSyncConfigStore.load`（若 P2 未做）、`CloudTableSyncService` 4 项、`CloudTableSetup.ensure*Table → register*Table`（6 个）、`CloudTableRegistry.ensurePlaylistsSchema → migratePlaylistsSchema` 与 `registerCore → registerPlaylistAndSongMetaTables`、`CloudLyricsSyncService.queueSave/queueClear → saveDetached/clearDetached`（同步 `LyricsCloudGateway`/`LyricsCloudGatewayImpl`/`LyricsCloudSyncBridge`）、`CloudUploadJournal` 2 项（若 P2 未做）、`CloudLibraryController` 3 个 `pull*/refresh* → sync*AndReload*`。
- **P4c controllers**（M，约 7 文件）：`PlayStatsController.load`（若 P2 未做）、`PlaylistController` 4 项（`loadPlaylistMemberships → loadAndBackfillMemberships`、`forceUploadLocalData → forceUploadLocalTables`、`rebuildPlaylistSongIds → rebuildAndPersistPlaylistSongIds`、`ensureFavoritesPlaylist → ensureAndNormalizeFavoritesPlaylist`）、`BlocklistController` 2 项（`loadBlockedStates → loadAndReconcileBlockedStates`、`reloadBlockedStatesFromCloud → syncBlockedStatesWithCloud`）、`LyricsController.ensureLyricsForSave → prepareLyricsForSave`、`ImportController` 2 项（`enqueueExternalImport → enqueueAndStartExternalImport`、`updateSongContentHash` 改名/参数名）、`PlaylistPickerController` 2 个查询、`MusicFolderService.isSourceMissing → probeSourceMissing`、`CloudCoverController.clear/flush → resetQueueAndPendingUpdates/flushPendingCoverPaths`。
- **P4d PlayerViewModel/services/pages**（M，约 10 文件）：`PlayerViewModel` 公开方法（`clearCache → resetAndRebuildCaches`、`ensureNotificationPermission* → requestNotificationPermission*`、`setUIContext/attachUI` 合并或改名、`next/previousTrack/previous → nextTrack/previousOrRestart/previousTrack` 与 `PlaybackNavigator` 同步）；`FormCardService.sync → publishPlaybackStateToWidgets`、`refreshDefaultCover → applyDefaultCoverAndPush`；`AudioService.stop → unloadAndReleasePlayer`（可选，保留公开 `stop` 薄门面时仅内部改名）；`pages/Index.ets` 的 `onCloudSyncStatusChanged → onCloudBadgeChanged`；`IndexSheetRouter.closeSettings`、`IndexSheetPresenter.closeAllSheets`、`SongActionController` 3 项、`SettingsCloudController.syncManually/toggle`（只改本类 `toggle`，勿批量改其他类同名方法）、`IndexManageController.enterManageFromGroup`、`ImportSyncNotificationService.prepare/readEnabledSync`。
- **P4e 可选大改**（单独提交/可延后）：`PlayerViewModel.nasBrowseController/nasImportController` 字段（约 95 引用）→ `nasLibraryController`/`nasTabController` 与 `onNasImporterViewChanged → onNasBrowseViewChanged`。

### 7.7 P5 — 历史词根 / 约定统一（风险中，工作量 M–L，拆 4 子批）

> 状态（2026-12-20）：已完成：P5a `c82b829`、P5b `d84eb79`、P5c `38c7799`、P5d `07b65d7`；P5d 采用 `Blocklist*` 代码术语且 R3 字符串原样保留；详见 §7.17。

- **P5a Online 集群**（§3.1，低–中，S–M）：`PlayerViewModel.ets` 的 `buildOnlinePlaybackCache/Audio → buildNasPlaybackCache/Audio`、`playNasOnline/playNasOnlineAll → playNasQueue/playNasAll`、局部 `wasOnline/onlineIndex/onlineSongs`；同步 `NasPlaybackController.ets:72,87,91`、`IndexBrowseController.ets:541,587`、`NasPlaybackController.test.ets` 的 `OnlineState/OnlineAudioState`；`NasLyricsMemory.ets:1,34 ONLINE_LYRICS_CAPACITY → NAS_LYRICS_CAPACITY`；`LyricsLocalFiles.ets:51-56 onlineContent → nasLyricsContent`；可选 `NasOnlineMetadataController` 家族 → `NasStreamMetadata*`（单独 commit 或延后）；`ContinuationSnapshot.onlineOnly` **不改**。
- **P5c 约定小项**（§3.5，中，M）：配置 setter 对齐（`CloudSyncConfigStore.setAudioWifiOnly/setAutoUploadImported` 与 `CloudTableSyncService.setAudioWifiOnlyEnabled/setAutoUploadImportedEnabled` 统一命名/返回语义）；`SongCollections.songsForIds` / `LibraryData.filterSongs` 过滤语义显式化（`unblockedSongsForIds`、显式 blocked 参数名或注释）；云端音频命名（`LibraryStorageService` 的 `cloudLibraryAudioDir/legacyCloudAudioDir` 与 `CloudAudioStore` 的 `removeUploadedAudioCopy/removeRestoredAudioCopy/removeLegacyCloudAudioCache` 对齐语义，注意同步 `AudioFileAccess/CloudAudioFileAccess/AudioFileAccess` 两层接口）。
- **P5b MusicFolder 字段/回调前缀**（§3.2，中高，L，可延后）：`PlayerViewModel` 的 `folderSyncing/folderAutoSyncing/folderSyncUri/folderSync*`、host 键 `folderSync/folderRegistry/folderAutoSync`（`LibraryHosts/PlayerHosts`）、`SettingsSheets/SettingsSections` 引用、`removeSongsForFolderSync`（`LibraryHosts/LibraryMutationController/MusicFolderSyncController`）统一 `musicFolderSync*/musicFolderAutoSync*/musicFolderRegistry`；只改内存字段/回调名，不改持久化 key（如 `autoSyncFolderKeys`）。
- **P5d Blocklist/Blocked 统一**（§3.5，L，默认暂缓）：先由用户决定统一术语（`Blocklist*` 或 `Blocked*`）再拆批，不与其他阶段混做。

### 7.8 P6 — 模块 / 文件 / struct 改名（风险中，工作量 M；大拆分进 backlog）

> 状态（2026-12-20）：已完成：P6a `df3c1b7`、P6b `d0aca93`、P6c `d34557f`；P6c 桌面卡片需人工冒烟；Backlog 大拆分未做，详见 §7.17。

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

> 状态（2026-12-20）：已完成（commit `663d6ee`）；按用户决定 **P7a 与 P7b 同版本合并执行**（旧 key 定义直接删除、未保留一版），与下方两阶段保留建议的偏差及完整映射见 §7.18。

按 §1.3 与 `docs/naming-compatibility.md §4.1`，拆 2 个发布批次，**不与其它阶段混做**：

1. **P7a（同一版本）：加新键并切换全部代码引用（旧键保留）**：
   - 在 `entry/src/main/resources/base/element/string.json` 与 `en_US/element/string.json` 为跨协议 `webdav_*` 和 `online_playback_*`/`nas_online_a11y` 新增 `nas_*` 对应键（同值；`webdav_unsupported` 新键文案改为通用 NAS/远端“不支持该操作/操作不支持”中英文，需产品确认）；旧 `webdav_*`/`online_*` 键全部保留；WebDAV 专用键不迁移（`webdav_badge`、`nas_protocol_webdav_*`、`webdav_http`、`webdav_allow_self_signed`、`webdav_self_signed_*`、`webdav_dns_failed`、`webdav_tls_failed` 等）。
   - 同阶段分批替换 `$r('app.string.webdav_*')` / `I18n.t('webdav_*')`、`NasErrorMapping.nasErrorToastKey` 返回 key、NAS UI 组件/播放提示/下载导入菜单/`Toast提示文案清单.md`，同步断言旧 key 的单测（`NasErrorMapping.test.ets`、`ContinuationNas.test.ets` 等）；完成后**代码中不再有旧 key 引用**（旧键仅作为资源定义保留一版，用于防动态 key 漏改与回滚）。
   - **删除时间点区分**：代码里的旧 key 引用在本阶段随版本一起切换，不需要等用户升级；资源 `string.json` 里的旧 key 定义留到下一版本 P7b 删除。
2. **P7b（下一版本）：删除旧 key 资源定义**：在 P7a 版本通过应用市场**正式全量发布并稳定后**（分阶段发布则等阶段完成/无回滚需求），确认代码/测试/`Toast提示文案清单.md`/`NasErrorMapping` 无旧 key 引用、中英文资源编译与人工核对通过，再删除已迁移旧 `webdav_*`/`online_*` 资源定义并更新文档。**不需要等所有用户升级**：旧版本用户使用的旧安装包自带旧资源，不受新版本删除旧 key 影响；只有云端/跨设备共享契约（Track B/C 等）才需要旧客户端升级覆盖。
- 验证：`check arkts`、`check lint`、`scripts/gate.ps1`、全量单测；**人工 UI 验收**（用户执行）：中/英文下 NAS 连接列表/新增编辑（WebDAV/SMB/DLNA）、错误 Toast（连接失败/鉴权/不支持）、发现菜单停止/重扫、下载导入菜单/进度、NAS 在线播放失败/流量提示，文案与旧版一致（除确认调整的 `UNSUPPORTED` 文案），切换语言即时生效。
- 回滚：P7a 可在同一阶段内拆“加新键”与“切代码引用”两个 commit（或合并单 commit）；P7b 之前旧资源键不删，保留上一版安装包即可回滚。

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
- P7 在删除旧资源键（P7b）之前保留旧键；P7a 若内部拆“加新键/切代码引用”两个 commit，可直接 revert 切代码 commit 回滚，旧键仍在不会缺资源。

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

### 7.17 执行记录（P3–P6，2026-12-20）

- **基线**：HEAD `25786b3`（P1/P2 完成）；`scripts/gate.ps1` exit 0（`.ai/evidence/gate-p3p6-baseline.log`）；全量单测 723/723（`.ai/evidence/unit-p3p6-baseline.log`）。工作区另有用户未提交的 SMB x86_64/文档改动，均未触碰/未纳入本批 commit。
- **P3（WebDAV 跨协议命名）**：commit `676b5f2`（`refactor: rename cross-protocol WebDAV symbols and port helpers (P3)`）。完成 §1.1/§1.4/§1.5：跨协议 SMB/NAS 符号与注释、WebDAV 专用 props/回调改名；`NasConnection` 新增 `DEFAULT_REMOTE_HTTP_PORT`/`DEFAULT_REMOTE_HTTPS_PORT`/`defaultRemotePort`（保留 `DEFAULT_WEBDAV_*`/`defaultWebDavPort`）；拆分 `NasUploadRetryRules.test.ets` 并注册；证据 `.ai/evidence/gate-p3.log`、`unit-p3.log`（723/723）。
- **P4（公开 API 语义化）**：
  - **P4b** `3ce340a`：cloud sync 公开 API 改名（`loadAndApplyCachedState`、`recordCloudSyncIntent`、`startOrStopCloudSync`、`migratePlaylistsSchema`、`registerPlaylistAndSongMetaTables`、`register*Table`、`saveDetached`/`clearDetached`、`syncCloudAudioAndReconcile`、`syncAndReloadCloudAudioManagement`、`syncAndReloadPlaylistsNow`）；`gate-p4b.log`/`unit-p4b.log` 723/723。
  - **P4c** `a266dc4`：Playlist/Blocklist/CloudCover 等控制器公开方法与参数语义化；`gate-p4c.log`/`unit-p4c.log` 723/723。
  - **P4d** `33b5a92`：PlayerViewModel/services/pages 改名（`resetAndRebuildCaches`、`requestNotificationPermission*`、`rebindUiAndAudioCallbacks`、`nextTrack`/`previousOrRestart`（`previousTrack` 保留）、`publishPlaybackStateToWidgets`、`applyDefaultCoverAndPush`、`onCloudBadgeChanged`、`closeSettingsAndRefreshLibrary`、`resetSheetUiState`、host `nextTrack` 键、`SongActionController` 改动、`SettingsCloudController.setCloudSyncEnabled`、`AudioService.stop` 保留门面并抽私有 `unloadAndReleasePlayer` 等）；`gate-p4d.log`/`unit-p4d.log` 723/723。
  - **P4e** `6603602`：`nasLibraryController`/`nasTabController`/`onNasBrowseViewChanged`；`gate-p4e.log`/`unit-p4e.log` 723/723。
  - **P4a**：§2 的 NightSeaDatabase 3 项已由 P2-A 完成，无额外改动。
- **P5（历史词根/约定统一）**：
  - **P5a** `c82b829`：Online→NAS 播放/歌词/流元数据（`buildNasPlaybackCache/Audio`、`playNasQueue/playNasAll`、`wasNasPlayback`/`nasQueueIndex`/`nasQueueSongs`、`NAS_LYRICS_CAPACITY`、`nasLyricsContent`、`NasStreamMetadataController.ets` 等）；`gate-p5a.log`/`unit-p5a.log` 723/723。
  - **P5b** `d84eb79`：MusicFolder 同步字段/host 键统一 `musicFolder*`（`musicFolderSyncController`、`musicFolderRegistry`、`isMusicFolderSyncing` 等），持久化 key 未变；`gate-p5b.log`/`unit-p5b.log` 723/723。
  - **P5c** `38c7799`：`setAudioWifiOnlyEnabled`/`setAutoUploadImportedEnabled`、`unblockedSongsForIds`/`filterUnblockedSongs`、`cloudLibraryDownloadDir`/`legacyCloudAudioCacheDir`/`cloudUploadStagingDir`（物理目录未变）；`gate-p5c.log`/`unit-p5c.log` 723/723。
  - **P5d** `07b65d7`：代码术语统一为 `Blocklist*`（`BlocklistState`/`BlocklistRepository`/`BlocklistSongsStore`、`blocklistIds`、`blocklistSongs`、`isBlocklisted`、`applyBlocklistStatesToNewSongs`、`didBlocklistStatesLoadFail` 等，含 UI/测试/诊断文案）；仅保留 R3 字符串 `'blockedStates'`/`'blockedIds'`、表名 `blockedstates`/`blocked_states`/`blocked_ids`、列名 `blocked`、资源 key `blocked_*` 与 `BlockedState.blocked` 属性；`gate-p5d.log`/`unit-p5d.log` 723/723。
- **P6（模块/文件/struct 与去重）**：
  - **P6a** `df3c1b7`：`NasImportCore→NasImportSession`（文件同步）；`SafeTask→BackgroundFailure`、`MatchScoring→LyricsMatchScoring`、`MissingSongs→MissingSongPolicy`、`SongCollections→SongFiltering`（文件/测试同步）；`Timing.ets` 按域拆为 `CloudSyncTiming`/`UiTiming`/`TabTiming`/`FolderSyncTiming`/`SearchTiming`/`NetworkTiming`/`PlaybackTiming`；`ContentFingerprint` 类迁入 `common/ContentFingerprint.ets`；`HashUtil.formCardHash` 拆至 `common/FormCardHash.ets`；`DisplaySize` 常量改 `PLAYER_COMPACT_HEIGHT_VP`/`SCREEN_COMPACT_HEIGHT_VP`；`MusicFolderRegistry→MusicFolderListController`（含 `MusicFolderListControllerHost`）、`CloudBadgeSnapshot→CloudBadgeController`、`SettingsPageController→SettingsPanelController`、`SortSheet→SongSortSheet`、`LibraryHeader→LibraryHeaderBar`、`LyricsOnlineSearch.saveService→saveAsLyricsService`。全量 lint + `gate-p6a.log` exit 0；`unit-p6a.log` 723/723。
  - **P6b** `d0aca93`：`FingerprintSampling` 新增共享纯函数 `fingerprintFromBlocks`（采样点/块大小/SHA-256/`v1:<size>:<digest>` 格式不变），TaskPool `computeFingerprintTask` 与主线程 `fingerprintLocal` 改为收集采样块后共用该核心；新增纯函数单测（总单测 723→724）；移除 `NasPath.normalizeRemotePath`/`guessAudioExtension` 与 `SongFileInfoService.fileName`/`extension` 纯转发包装，调用方直调 `RemotePath`/`AudioFormats`/`FolderPath`；按计划保留 `MusicFolderService.dedupKey/displayUserPath/ensureTrailingSlash/folderName` 领域语义包装。全量 lint + `gate-p6b.log` exit 0；`unit-p6b.log` 724/724。
  - **P6c** `d34557f`：`MusicCard.ets→MusicSquareCard.ets`、struct 改名、`form_config.json` `src` 更新；form `name`（`music_card` 等）保持不变，未改 `form-card-ids/types/state`/RPC/通知；`gate-p6c.log` exit 0（含 build）、`unit-p6c.log` 724/724。
  - **P6 Backlog（未做，审计另行设计评审）**：`NasImport*` 家族大改 `NasTab*`、`MusicFolderService`/`PlaybackSessionBinder`/`PlayerViewModel`/`Index`/`MusicFolderRegistry` 服务拆分。
- **验证汇总**：P3–P5d、P6a 各批 `devecocli check arkts` 0 errors、全量 lint Errors 0、`scripts/gate.ps1` exit 0、全量单测 723/723；P6b/P6c 全量单测 724/724（新增纯函数指纹测试）；最终全仓旧符号 grep 仅剩 R3 字面量 `'blockedStates'`/`'blockedIds'`（以及未改的 `blocked` 列/属性）；R3 字面量计数与基线 `db72d41` 核对未变（`blockedStates`/`blockedIds`/`blockedstates`/`blocked_states`/`blocked_ids`/`folderUris`/`folderUri`/`autoSyncFolderKeys`/`music_player`/`cloud_sync`/`cloud_sync_intent`/`nightsea.webdav.`/`webdav://`/`v1` 等）；`form_config.json` 仅 `src` 一行变更。日志证据：`gate-*.log`、`unit-*.log`、`lint-p5d…p6c.log`、`arkts-p6a…p6c.log`。
- **人工验收**：P6c 桌面卡片需用户人工冒烟（桌面添加 `music_card` 2×2 卡片、播放/暂停/上下首/收藏操作、封面与标题/歌手刷新、重启/切歌后保持、既有卡片实例不丢失）；其余纯改名不改 UI 行为/文案。

### 7.18 执行记录（P7，2026-12-20）

- **范围与偏差**：按用户 2026-12-20 确认，P7a 与 P7b 同版本合并执行：在 `base` / `en_US` 资源中直接替换/删除旧 key 定义，**未保留旧 key 一版**。旧版本安装包自带旧资源，不影响未升级用户；若需回退本版本，应回退 commit `663d6ee`/安装包。R3 持久化/跨设备/非迁移资源契约未改。
- **资源键迁移（commit `663d6ee`，`refactor: migrate legacy resource keys to NAS naming (P7)`）**：
  - 共迁移 65 个旧 key：跨协议 `webdav_*` 60 个 → `nas_*`（同值）；`online_playback_failed`/`online_playback_unavailable`/`online_playback_mobile_data_warning` → `nas_playback_*`；`nas_online_a11y` → `nas_playback_a11y`；`import_from_webdav`/`import_from_webdav_hint` → `import_from_nas`/`import_from_nas_hint`（同值）。
  - `webdav_unsupported` → `nas_unsupported`，中文文案改为“不支持该操作”、英文改为“This operation is not supported”（用户确认）。
  - 保留 14 个 WebDAV 专用 `webdav_*` key：`webdav_badge`、`webdav_http`、`webdav_allow_self_signed`、`webdav_self_signed_warning/title/message/enable`、`webdav_http_insecure`、`webdav_dns_failed`、`webdav_tls_failed`、`webdav_cleartext_blocked`、`webdav_not_found`、`webdav_timeout`、`webdav_protocol_failed`；`nas_protocol_webdav_*` 保持不变。
  - 冲突处理：`webdav_downloading`（`正在下载 %s`，资源 key 死引用，代码/测试/文档 0 引用）与既有 `nas_downloading` 重名，直接删除旧条目，不新增重复 key；`nas_downloading` 保持“NAS 下载中 / Downloading from NAS”。
  - 同步修改 26 个 ArkTS 文件（23 业务 + 3 测试）、两份 `string.json` 与 `Toast提示文案清单.md`（`nas_playback_mobile_data_warning` key 与 `NasPlaybackController.ets › startNasTarget()` 代码位置）。
  - 验证：`check arkts` 26 files 0 errors（`arkts-p7.log`）、full lint Issues 29 / Errors 0（`lint-p7.log`）、`scripts/gate.ps1` exit 0（`gate-p7-final.log`，含 build/encoding/invalidation/schema/silent catch/V1-V2）、全量单测 724/724（`unit-p7.log`，Failure 0/Error 0）；旧 key grep 在代码/测试/Toast 为 0；base/en 含全部新 key 且旧 key 仅剩保留白名单；`webdav_downloading` 已移除；base 626 / en 625 keys（en 缺 `app_orientation` 与基线一致）。
- **人工 UI 验收（用户执行）**：中/英文下 NAS 连接列表/新增编辑（WebDAV/SMB/DLNA）、`ImportSheet` “连接到NAS / NAS / WebDAV / SMB”行、错误 Toast（含 `UNSUPPORTED` 新文案“不支持该操作 / This operation is not supported”）、发现停止/重扫、下载导入菜单/进度、NAS 在线播放失败/流量提示；切换语言即时生效。

---

## 8. APP 版本平滑升级与发布计划（2026-12-20）

> 状态：截至 2026-12-20，P1/P2 已完成（见 §7.16）；本节约定后续各阶段的发布顺序、备份/升级步骤与验收要求。R3 不可改标识汇总见 8.2。

### 8.1 结论

- **已完成部分（P1/P2）可以平滑升级**：只改源码符号、导入路径、日志 tag、死代码/仅测试符号与内部方法名；未改任何 R3 持久化/跨设备/外部契约（数据库/表/列、Preferences key、云同步表与协议、AssetStore 别名、`webdav://`、`v1:`/`meta:`、`ContinuationSnapshot` 字段、Widget form `name`、通知 ID、资源 key 与用户文案均保持原样），数据库 schema 仍为 9。旧版→新版覆盖安装**不需要数据迁移**，旧/新版本可共享同一份本机与云端数据。
- **未完成部分分类**：

| 阶段 | 能否平滑升级 | 关键条件 |
|---|---|---|
| P3–P6（命名/文件/struct） | ✅ 可以 | 纯代码/文件改名，无数据迁移；P6b 必须保持内容指纹 `v1:<size>:<sha256>` 格式；P6c Widget 改名必须保留 form `name` 并同步 `form_config.json` 的 `src`，需人工卡片冒烟。 |
| P7（i18n 资源键） | ✅ 按两阶段迁移可以 | P7a 同版本在两份 `string.json` 加 `nas_*` 新键并完成代码/测试/`NasErrorMapping`/`Toast提示文案清单.md` 切新键，旧 `webdav_*`/`online_*` 仍保留一版 → P7b 下个版本在 P7a 正式全量发布稳定、确认无旧 key 引用/回滚依赖后删旧资源 key；不得同一版本直接删旧 key，且不需要等所有用户升级（旧包自带旧资源）。 |
| Track B（B1/B2/B3 兼容清理） | ⚠️ 默认不保证任意老版本直升级 | B1 条件性；B2 删除旧格式读取、B3 删除 SQLite/Prefs/统计/屏蔽/云表迁移，直接删除会使老版本用户升级失败或丢数据。必须先确定最低支持版本、经过数据归一化版本、备份并用旧版本数据包验证；B1→B2→B3 分开，B3 最后。 |
| Track C（`meta:*`→`v1:*` 加固） | ⚠️ 需单独设计 | 本质是数据迁移；需双读/rekey 迁移、备份与集成测试。当前未改，因此现有构建仍保持兼容。 |

- **推荐发布节奏**：R1（当前 P1/P2）→ R2（P3–P6）→ R3（P7a：加新键+切代码，旧键保留）→ R4（P7b：下版本删旧键，可选）→ Track C（可选）→ Track B（条件性，B1→B2→B3）。
- 当前 HEAD 可直接作为 R1 发布；**发布前必须递增 `AppScope/app.json5` 的 `versionCode`/`versionName`**（见 8.3）。

### 8.2 平滑升级边界与前提

- **不变边界**：全部 R3 标识（数据库/表/列/云同步表、Preferences key/文件名、本地目录、AssetStore 别名、`webdav://` 与去重键格式、协议值、`Song.id`/`SongKey`/`v1:` 指纹、`onlineOnly`、接续 Want 参数、Widget form `name`、通知 ID、LRC 类型、页面路由、资源 key 与文案）在任何纯命名阶段都不得改变。
- **升级方式**：同一 `bundleName`、同一签名、更高 `versionCode` 的包**覆盖安装**（不卸载、不清应用数据）；`versionCode` 未递增或签名不一致可能导致无法覆盖安装，卸载安装会丢失本机数据。
- **跨设备/云端**：在旧客户端退役前，不得删除旧客户端仍读写的云表、接续快照字段（尤其 `onlineOnly`）、NAS 墓碑/归一化逻辑或旧协议值；Track B 中云端相关清理需所有设备客户端升级后再评估。
- 当前版本号位置：`AppScope/app.json5` 仍为 `versionCode: 1000023`、`versionName: "1.5.2"`（P1/P2 未改）；发布前只递增版本号/版本名，不改 `bundleName`、签名、页面路由与 Widget form `name`。

### 8.3 当前 R1（P1/P2）发布与升级步骤

1. **递增版本号**：修改 `AppScope/app.json5` 的 `versionCode`（当前 `1000023`）并更新 `versionName`（当前 `1.5.2`）。
2. **标准验证**：`scripts/gate.ps1`（check arkts/lint/build/encoding/invalidation/schema/silent catch/V1-V2）、全量单测（以 `test_result.txt` Failure/Error=0 为准）、按需设备/模拟器冒烟；证据保留在 `.ai/evidence/`。
3. **构建签名包**：使用与已发布版本相同的签名配置构建 release 包。
4. **用户升级**：在旧版本上直接覆盖安装新包（应用市场更新或系统包安装器），**不要卸载或清除应用数据**；启动应用完成初始化。本轮没有新增数据库/Preferences/资源迁移。
5. **升级后验收**：按 8.5 清单逐项确认。
6. **回滚**：P1/P2 不改 schema（仍为 9）与持久化格式，出问题可 `git revert` 对应 commit 并重新安装旧签名包；测试机/高风险环境升级前先备份 `nightsea.db`、Preferences（`music_player`、`cloud_sync`、`cloud_sync_intent`、`account`）及必要文件目录，异常时还原备份。

### 8.4 后续阶段发布顺序

- **R2（P3–P6）**：按小批次提交/发布；每批标准门禁与全量单测；无数据迁移。P6a 文件/struct/类改名需全量 `check arkts`；P6b 指纹去重必须保持 `v1:<size>:<sha256>` 格式与现有指纹测试，不得改变采样/编码算法；P6c Widget 文件/struct 改名需同步 `form_config.json` 的 `src` 并保留 form `name`，由用户做桌面卡片人工冒烟。
- **R3（P7a）**：同一版本内新增 `nas_*` 资源键（旧 `webdav_*`/`online_*` 资源定义全保留），并切代码、单测、`NasErrorMapping` 返回 key 与 `Toast提示文案清单.md`；人工核对中英文 NAS 连接/错误 Toast/发现/下载导入/在线播放提示与文案清单。阶段内可拆“加新键”“切代码”两个 commit（或合并单 commit）。
- **R4（P7b，下一版本，可选清理）**：R3（P7a）在应用市场正式全量发布并稳定、确认无外部/回滚依赖与旧 key 引用后，再删除已迁移旧 resource key 并更新文档；**不需要等所有用户升级**（旧版本安装包自带旧资源），只有跨设备/云端共享契约才需旧客户端升级覆盖。
- **实际执行（2026-12-20）**：按用户确认 P7a/P7b 同版本合并执行（commit `663d6ee`），旧 key 已直接删除、未保留一版；详见 §7.18。
- **Track C（可选，独立版本）**：单独设计并实现 `meta:*`→`v1:*` 的 rekey 或双读迁移（`PlayStatsController`、`LyricsCacheStore.lyricsSourcePrefs`、`PlaylistController` 成员、`CloudLibraryMerge/CloudLibraryRules/CloudLibraryController` 云行匹配与墓碑）；升级前备份，补集成测试，评估 `CloudLibraryMerge` 对 `v2:` 的前瞻；不与命名/资源批次混做。
- **Track B（条件性，独立分支）**：
  1. 入口条件：用户/产品确认最低支持版本且无低于该版本的活跃用户；备份 `nightsea.db` 与 Preferences；准备旧版本数据包与升级验证路径；完成清理前检查清单。
  2. 前置：可先发布一个数据归一化版本，把旧格式/旧 `folderUri`/旧歌单 ID/Preferences→RDB/`v2→v9` 等迁移到当前格式，并确认活跃用户升级比例；Track C 的测试补齐可作为回归安全网。
  3. 清理顺序：B1 低风险（旧通知、默认封面 v1、旧卡片快照/无类型记录回退、旧云封面回退、无行为标记）→ B2 旧格式只读（旧分隔符、`folderUri`、`sortNewestFirstMigrated`、`playlistIdScheme`、`playlistCloudMigratedV2`、`lyricsIndex` 回退、旧云音频目录、缺 `folder` 默认值、旧接续快照、首次云歌词回填/孤儿清理）→ B3 高风险数据库/Prefs 迁移（`runMigrations` v2→v9、`adoptLegacySchema`/`runV1BaselineMigrations`、`archiveLegacySongsTable`、各 `rebuild*IfNeeded`、Preferences→RDB 与 `rdbReady=false` 可靠性回退拆分、统计/屏蔽/收藏迁移、云表迁移与 NAS 旧连接归一化）。
  4. 每项先补特征测试再删代码；B3 每次只清一类并先用旧 DB/Preferences 备份做升级、不丢数据验证；云表/接续/NAS 墓碑兼容必须等所有旧客户端升级后再清理。
  5. Track B 不删除 G 类可靠性、H 类外部格式、I 类歌曲指纹兼容（`SongKey`/`meta:`/`v1:`/`contentHash`/懒补指纹/接续兜底/`blockedMetaStates` 等）。

### 8.5 升级后验收清单

- 本机数据：曲库歌曲数量/顺序、歌单与收藏、播放统计、播放记录、屏蔽列表、排序与设置。
- NAS：WebDAV/SMB/DLNA 连接列表、密码是否仍可用、浏览/下载导入/上传、NAS 播放与在线元数据/封面。
- 云同步：账号登录态、云同步开关与审计、云表 `playlists`/`playlistmembers`/`songmeta`/`songfiles`/`songcovers`/`songlyrics`/`blockedstates`/`nasconnections` 正常同步，无重复/丢失行。
- 媒体与状态：歌词/封面缓存、当前歌曲与进度恢复、NAS 接续（同设备/跨设备）、非 Wi-Fi 流量提示。
- 系统集成：桌面 Widget 卡片仍可显示/播放控制、通知 ID 与通知行为、后台任务、设置项与主题。
- 兼容性：旧版本客户端与新版客户端同时运行时的云端数据、接续快照与资源无关；P7 阶段额外核对中英文文案；日志无未捕获异常/迁移失败告警。

### 8.6 测试机/开发升级验证步骤

1. 在测试设备安装旧基线（至少当前已发布版本；若计划推进 Track B，还需准备更老的 schema/Preferences 数据包），构造覆盖 8.5 的代表性数据（歌曲/歌单/统计/屏蔽/文件夹、NAS 连接、云账号与云表、歌词/封面缓存、接续、卡片）。
2. 停止应用，备份应用数据：`nightsea.db`、Preferences（`music_player`、`cloud_sync`、`cloud_sync_intent`、`account`）及必要文件/缓存目录；记录备份名与时间。
3. 使用同签名、更高 `versionCode` 的新包覆盖安装（不卸载、不清数据）。
4. 启动应用，等待初始化/迁移/云同步完成；按 8.5 逐项对比升级前后数据与行为。
5. 若异常：停止应用，还原备份或重新安装旧包，保留日志/截图证据并 `git revert` 对应提交；修复后重新从步骤 1 验证。

### 8.7 风险清单

- 版本号未递增/签名不一致 → 无法覆盖安装；卸载安装会丢本机数据。
- Track B 过早删除旧读取/迁移代码 → 老版本用户直接升级失败或数据丢失；B3 中云表 DROP 重建/旧墓碑清理波及跨设备旧客户端。
- P6c 修改 Widget form `name` → 用户桌面已有卡片实例失效；P6b 改变指纹格式/算法 → 跨设备歌曲匹配与云 `songKey` 去重失效。
- P7 同一版本直接删旧资源 key → 回滚/灰度期间文案缺失或资源编译问题；须保留旧键一版，按 P7a（加新键+切代码）→ P7b（下一版本删旧键）两个发布阶段执行。
- Track C rekey 不当 → 统计/歌词来源/歌单成员/云行键漂移或丢失；必须双读/rekey + 备份 + 集成测试。
- 系统通常拒绝安装更低 `versionCode` 的包；回滚需保留旧签名包与数据备份（或按平台支持的降级方式处理）。

### 8.8 关联文档

- `docs/legacy-naming-audit.md`：§1–§6 命名与兼容边界、§7.10 Track B、§7.11 Track C、§7.12 建议执行顺序、§7.16 P1/P2 执行记录、§9 R3 数据兼容迁移方案。
- `.ai/lessons.md`：gate/单测/lint 的正确命令与重定向注意事项；验证证据统一存 `.ai/evidence/`。

---

## 9. R3 数据兼容迁移方案（草案，2026-12-20）

> 范围更新（2026-12-20）：经用户确认采用 **方案 B**：**云端与跨设备 R3 契约全部冻结不改**，本轮仅允许本地单设备迁移（本地 RDB `blocked_*` 表、Preferences `blocked_*` 键，临时目录/AssetStore/文件夹键可选）；详见 §9.7。

> 适用范围：仅处理已写入本机/云端或跨设备/系统绑定的历史命名（R3）。纯命名批次（P1–P7）已完成；本方案与 Track A 分离，**不做源码级直接改名**，所有 R3 修改必须是版本化数据迁移 + 兼容窗口 + 验证/回滚方案。G 类可靠性、H 类外部格式、I 类歌曲指纹兼容（`SongKey`/`meta:`/`v1:`/`contentHash`/懒补指纹/接续兜底/`blockedMetaStates` 等）不在此方案中删除或改名。

### 9.1 原则与不变量

- **先兼容、后切换、再清理**：云端/跨设备项新代码先双读/双写（或新表/新键并存）；本地单设备项只做单向迁移 + 旧结构只读回退（不向旧格式回写）。确认旧数据可读、升级数据完整、回滚路径明确后，才在后续版本删除旧读取代码。
- **本地数据与云端数据分开处理**：本地 `nightsea.db`、Preferences、目录、AssetStore、路径前缀可按版本升级；云表、跨设备快照与 Want 参数必须考虑**未升级旧客户端仍读写同一份云端/跨设备数据**，不能用“本机已升级”作为删除条件。
- **幂等、可重试、失败可恢复**：每个迁移步骤必须能在中断/失败后重试且不重复写、不丢行；失败时保留旧表/旧键/旧文件并继续走旧读取路径；日志不得静默吞掉迁移失败。
- **一次一个领域**：每次只迁一类数据、单独 commit、单独递增 `versionCode`/`versionName`、单独验证与回滚；不把云表、目录、DB、AssetStore 混在一个版本。
- **不可变基线**：当前本地 schema 版本为 `SchemaVersion.ets` 的 `LOCAL_SCHEMA_VERSION = 9`，基线代码为 P1–P7 完成后的 HEAD（P7 commit `663d6ee`）。迁移前必须准备覆盖当前已发布版本及更老 schema/Preferences 的旧数据包。
- **先决策后编码**：下表“目标”列是建议方案；是否真的改、最小支持版本、发布时间窗需用户/产品确认后再进入实现。无明确收益的 R3 项**推荐长期保留**，比强行迁移更安全。

### 9.2 R3 清单、目标与迁移策略

| 类别 | 当前字面量/位置 | 建议目标 | 迁移策略 | 建议优先级 |
|---|---|---|---|---|
| 本地 RDB 表 | `blocked_states`、`blocked_ids`（`NightSeaDatabase.ets:23-26,43`；`BlocklistRepository.ets:61,106,121,142,172,179`） | `blocklist_states`、`blocklist_ids` | schema 9→10：新表 + 事务内复制 + 行数/关键字段校验；保留旧表一版，代码先双读新表/回退旧表，后续版本再停写并清理旧表 | 中（本地可控） |
| RDB/JSON 字段 | `blocked` 列（`blocked_states`、`blockedstates`）与旧 Preferences 状态 JSON 的 `blocked` 字段 | **建议保留**（布尔语义“是否屏蔽”，不是表名词根误用）；若产品要求再评估 `blocklist` | 字段保留；表/键改名时列值原样复制，不做语义转换 | 低（保留） |
| 本地 Preferences 键 | `blockedStates`、`blockedIds`（`BlocklistRepository.ets:194,238,248,274`；迁移清理 `LibraryStorageService.ets:203,340-341`） | `blocklistStates`、`blocklistIds` | 新键写入 + 旧键并存一版；读取新键优先、旧键回退；迁移校验后下一版本清旧键；损坏值仍按现有 `backupCorruptValue` 保留 | 中 |
| 旧 Preferences→RDB 键 | `songs`、`playlists`、`playStats`、`folderUri`、`libraryRdbMigrated` 等（`SongRepository.ets:66,103`、`PlaylistRepository.ets:39,90`、`PlayStatsRepository.ets:74,165`、`MusicFolderListController.ets:181-193`） | 不迁名；仅按 Track B 等待最低支持版本后删除旧读取/迁移代码 | `folderUri` 已完成一次性迁移并清空；其余在最低 schema/版本确认前继续保留兜底读取 | 低（Track B） |
| 文件夹/运行期键 | `folderUris`、`autoSyncFolderKeys`（`MusicFolderListController.ets:162,193`、`MusicFolderAutoSyncScheduler.ets:10`） | 可选 `musicFolderUris`、`musicFolderAutoSyncKeys`，或保留 | 若迁：Preferences 新旧键双读一版，只写新键、不回写旧键；`autoSyncFolderKeys` 的值是 `dedupKey(uri)`，与路径前缀迁移耦合，必须同批验证 | 中 |
| 云同步表 | `blockedstates` 与 `blocked` 列（`SchemaSql.ets:28-30`、`CloudTableDefinitions.ets:9`、`sync_schema.json`） | **建议暂不迁移**（跨设备契约；如必须改，目标可为 `blockliststates`） | 新建云端兼容表/列 + 客户端双读双写 + 全量回填 + 观察期 + 最低客户端版本确认后再切读/删旧；不得单端直接改名 | 高 / 暂缓 |
| 云端/共享列 | `nasconnections` 的 `protocol='webdav'`、旧列迁移 `basePath→rootPath`、`protocolConfig` 旧注释/默认值 | 协议值保留；旧列仅在 Track B 清理迁移代码 | 迁移代码继续兼容旧列；旧客户端仍可能写 `basePath`/旧行时不删；新连接按当前 schema 写 | 低（Track B） |
| 路径前缀 | `webdav://` 持久化在 `Song.sourcePath`/`sourceFolder`、去重键/身份键（`NasDedup.ets:5`、`NasPath.ets:59`、`NasImportRules.ets:74`） | 可选 `nas://`，或**长期保留** | 若迁：解析器双读 `webdav://` 与 `nas://`；新导入写新前缀；对已有 `songs` 行做版本化重写并校验去重/身份键（不改变 `Song.id`/`SongKey`/`contentHash`）；保留旧前缀回退并备份旧值 | 高 / 可选 |
| AssetStore 别名 | `nightsea.webdav.<connectionId>`（`NasSecretStore.ets:6`） | 可选 `nightsea.nas.<connectionId>` | 从 `nasconnections`（含必要的历史连接 ID）枚举别名；旧别名读出→写入新别名→校验→保留旧别名一版；新代码新别名优先、旧别名回退；新连接只写新别名；失败保留旧密码路径 | 中高 / 可选 |
| 运行期临时目录 | `cacheDir/webdav` 默认、`cacheDir/webdav-tab`（`NasImportController.ets:100`、`PlayerViewModel.ets:509`） | `cache/nas`、`cache/nas-tab` | 启动时若新目录不存在则优先复用/重命名旧目录（或清空后重建）；失败回退旧目录；不涉及用户数据，风险低 | 低（可选） |
| 本地云端文件目录 | `filesDir/cloud_library`、`cacheDir/cloud_audio`（`LibraryStorageService.ets:125-130`、`CloudAudioStore.ets:60,79,104,148`、`CloudDeleteStore.ets:163`） | **建议保留**（云音频语义清晰，非 WebDAV 历史词） | 若未来改：文件原子迁移 + 校验 + 更新 `Song.filePath`/`coverPath`/云端引用 + 保留旧目录回退；收益低，默认不做 | 高（不做） |
| 跨设备接续 | `ContinuationSnapshot.onlineOnly`、Want 参数键 `nightsea.extra.param.continueSnapshot`（`ContinuationSnapshot.ets:4,29,45-46`、`EntryAbility.ets:147`、`ContinuationNasRules.ets:56`） | 字段可选 `nasOnly`；Want 参数键**保留** | 若改字段：提升 `CONTINUE_SCHEMA_VERSION`，解析同时接受旧/新字段，源端双写或至少兼容期继续写旧字段；等所有可能对端客户端支持新字段后再删除旧字段；Want 参数键不轻易改 | 高 / 需跨设备评审 |
| Widget/系统契约 | form `name`（`music_card` 等）、`form-card-ids/types/state.json`、`form-card-backdrop-`、`default_cover_v2.png`（`FormCardService.ets:53-59`、`form_config.json`、`DefaultCoverService.ets:10-11`） | **永久保留**（form `name` 尤其不可改）；新卡片使用新 form name | 改名会使已添加桌面卡片失效、快照不可读；仅新增 form 时启用新名字，旧 form 保留服务既有实例 | 保留 |
| 资源 key/协议专用名 | 保留的 14 个 WebDAV 专用 `webdav_*` resource key、`nas_protocol_webdav_*`、`PROTOCOL_WEBDAV='webdav'`、`WEBDAV_DISCOVERY_ORDER_PREFIX='webdav:'`、`WebDav*` 源码文件（见 §1.6） | 保留 | 属于 WebDAV 协议专用或已按 P7 决策保留的契约；不属于 R3 迁移对象 | 保留 |

### 9.3 迁移执行阶段（建议顺序）

> 说明：本节保留完整 R3 方案作为设计参考；当前采用方案 B（§9.7），仅执行本地 R3-L0～L3，云端/跨设备阶段 R3-P3/P4 冻结不执行。方案 B 下本地迁移**不向旧格式回写/镜像**，旧表/旧键仅保留一版用于迁移失败回退。

**阶段 R3-P0：准备与基线（无数据变更）**

1. 确认目标命名、最小支持版本、应用商店发布/灰度策略；把决定写入本文档与发布单。
2. 准备旧数据包：至少覆盖当前已发布版本与 schema 8/9、Preferences 旧格式、含 NAS 连接/密码、歌曲/歌单/统计/屏蔽、云同步账号/表、接续快照、Widget 快照；记录每类行数/校验值。
3. 准备恢复流程：停止应用→备份 `nightsea.db`、Preferences（`music_player`、`cloud_sync`、`cloud_sync_intent`、`account`）、必要文件目录→安装同签名更高 `versionCode` 新包→启动验证；异常时还原备份/旧包（schema 升级后旧包不能直接读新库，见回滚）。
4. 先补迁移相关纯函数/单测（映射、解析、双读回退、故障重试），标准门禁全绿后再进入 R3-P1。

**阶段 R3-P1：运行期临时目录（可选、低风险）**

- 先把 `cacheDir/webdav`、`webdav-tab` 的解析改为“新目录优先 → 旧目录回退”，再在启动时安全重命名/清理旧目录；无需改数据库与 Preferences；验证中断下载、NAS 浏览/上传无回归。可单独小版本发布。

**阶段 R3-P2：本地 RDB 表 + Preferences 键（`blocked_*` → `blocklist_*`）**

1. 提升 `LOCAL_SCHEMA_VERSION`（建议 9→10），新增 `runMigrations` 分支；只处理 `blocked_states`/`blocked_ids` 的建新表、复制、校验；旧表暂不删除。
2. 复制在事务内完成；逐表校验行数及关键字段（`songKey`、`updatedAt`、`blocked`）；校验失败回滚事务、记录错误并继续使用旧表读取，不得中断应用启动。
3. `BlocklistRepository` 改为“新表优先、旧表回退”；写入只写新表，不向旧表回写（旧表保留一版作为只读迁移源/迁移失败回退）；Preferences `blockedStates`/`blockedIds` 新键写入并保留旧键回退（不回写旧键）；损坏值保持现有备份逻辑。
4. 验收：旧数据包升级后屏蔽列表数量/顺序/云端合并/取消屏蔽墓碑一致；全量单测 + 门禁 + 旧版本数据包升级记录；下一版本确认最低支持版本 ≥10 后再删除旧表/旧键读取（Track B）。
5. 可选同阶段处理 `folderUris`/`autoSyncFolderKeys` 改名；但它们与 `webdav://` 前缀/身份键耦合，若路径前缀不迁移则建议保留原名，避免出现半套新键。

**阶段 R3-P3：AssetStore 别名与路径前缀（可选、高风险，默认不做）**

- **AssetStore `nightsea.webdav.` → `nightsea.nas.`**：迁移前枚举有密码的连接 ID；逐条读旧别名、写入新别名、回读校验；新连接写新别名，读取“新别名优先、旧别名回退”；旧别名至少保留一个版本；失败保留旧路径，绝不删除旧密码导致用户重输。必须覆盖 `ASSET_NOT_FOUND`、锁定/权限失败重试与取消。
- **`webdav://` → `nas://`**：先让解析器同时识别两种前缀；新导入写新前缀；已有数据用版本化迁移重写 `songs.sourcePath`/`sourceFolder` 及派生去重/身份键，但**不得改变 `Song.id`、`SongKey`、`contentHash`、`v1:`**；迁移前备份关键值，迁移后校验歌曲数/来源匹配/文件夹同步/去重结果。若无法保证云端/旧客户端兼容，保持 `webdav://` 不变。
- 文件目录 `cloud_library`/`cloud_audio` 不随本阶段改；若产品坚持改，需单独走“复制目录→校验文件数与大小→更新所有 `Song.filePath`/封面引用→保留旧目录回退”，不与别名迁移混做。

**阶段 R3-P4：云表与跨设备字段（高风险，需最低客户端版本）**

- 云表 `blockedstates`/`blocked` 列：**默认保留**。如确需改名：先新增云端兼容表/列，客户端双读/双写并回填，等所有旧客户端升级且云端观察期无异常后再切读、最后删旧；不得单端 `DROP`/重建（尤其云同步会波及未升级设备）。
- `ContinuationSnapshot.onlineOnly`：若改 `nasOnly`，提升 `CONTINUE_SCHEMA_VERSION`，解析层同时接受两种字段；源端过渡期兼容新旧接收端，等跨设备两端都可升级后再切写新字段；Want 参数键 `nightsea.extra.param.continueSnapshot` 保留。
- 云同步表/字段任何变更先验证 `sync_schema.json` 与所有客户端版本一致；无法确认旧客户端覆盖时只做并发兼容，不做删除。

**阶段 R3-P5：清理（Track B，分批最后做）**

- 只有最低支持版本确认、旧版本客户端不再读写旧格式、升级验证覆盖后，才删除旧表/旧键/旧读取分支；`nightsea.db` 的 `runMigrations`、Preferences→RDB fallback、旧 `folderUri` 等仍按 §7.10 的 B1→B2→B3 分批，不与 P1–P7 或 R3 迁移同批。

### 9.4 验证与回滚

- **每阶段验证**：标准门禁（`check arkts`/lint/`scripts/gate.ps1`）+ 全量单测 + 新增迁移特征/回退单测；用旧数据包执行覆盖安装并对比升级前后数据（行数、关键字段、列表可见性、云端无重复/丢失；Widget 卡片仍可加载；NAS 连接/密码/浏览/同步正常）；证据与备份说明写入 `.ai/evidence/`。
- **故障注入**：迁移中断、重复执行、旧表缺失、读新表失败、损坏 Preferences、AssetStore 查询失败、文件重命名失败；确保回退旧路径成功且不二次破坏数据。
- **回滚边界**：
  - schema 升级（v10）后旧安装包不能直接把新库当旧库读取；回滚到旧版本必须**先还原 `nightsea.db` 备份/保留的旧库文件**并按 8.6 流程验证，不能仅换回旧包；
  - Preferences/AssetStore 过渡期保留旧键/旧别名，代码可直接回退到双读版本；
  - 云表/跨设备字段在双写期可切回旧读；一旦删除旧表/旧字段，只能靠备份/云端恢复，必须列为不可逆变更并在发布前单独审批；
  - 每阶段独立 commit，失败用 `git revert <commit>` + 数据备份恢复，禁止 `reset --hard`。

### 9.5 待确认决策（进入实现前）

1. **范围（2026-12-20 已确认）**：采用 **方案 B**——云端/跨设备 R3 契约全部冻结不改；本轮仅考虑本地单设备迁移，详见 §9.7。
2. **本地目标命名**：`blocklist_states`/`blocklist_ids`/`blocklistStates`/`blocklistIds` 是否采用；`blocked` 列/属性保留；`folderUris`/`autoSyncFolderKeys` 是否保持原名。
3. **最小支持版本与发布窗口**：是否接受一次 `LOCAL_SCHEMA_VERSION 9→10` 升级；需多少版本观察后才清理旧表/旧键。
4. **可选本地项**：`cacheDir/webdav`/`webdav-tab` 临时目录、`nightsea.webdav.` AssetStore 本机别名、`folderUris`/`autoSyncFolderKeys` 是否纳入本轮；`webdav://` 因跨设备快照耦合**不纳入**；云表/接续项不在本轮决策范围（已冻结，若未来要改另开设计评审）。

### 9.6 当前建议

**方案 B 为当前采用方案**：本轮只做纯本地迁移，优先 **R3-L1 本地 `blocked_states`/`blocked_ids` → `blocklist_states`/`blocklist_ids`（schema 9→10，保留 `blocked` 列/属性）与 Preferences `blockedStates`/`blockedIds` → `blocklistStates`/`blocklistIds`**；可选 **R3-L2** 运行期临时目录 `webdav`/`webdav-tab` → `nas`/`nas-tab` 与 AssetStore 本机别名 `nightsea.webdav.` → `nightsea.nas.`（确认需要再做）。云表、云端文件目录、`ContinuationSnapshot`、`webdav://`、Widget form name/`form-card-*` 等按 §9.7 永久冻结，原 R3-P3/P4 高风险跨端方案不执行。先完成 Track C 测试补齐（§7.11）与本地迁移/RDB 备份验证，再启动任一本地迁移发布。

### 9.7 方案 B（当前采用）：云端/跨设备冻结，仅本地迁移（2026-12-20 确认）

**范围决定**：用户确认**不修改任何云端数据和跨设备契约**；本轮仅做本机单设备迁移，不涉及未升级旧客户端双写，也不改动 `sync_schema.json`、云端表结构或接续快照格式。

**本地不回写原则**：

- 同一设备上不存在旧客户端与新客户端并发读写本地数据；迁移只需**单向读取旧结构 → 写入新结构一次**。
- 新版本只写新表/新键/新别名，**不向旧表/旧键/旧别名回写或镜像**，也不为未升级旧客户端保留双向兼容。
- 旧表/旧键/旧别名保留一版仅用于：迁移前读取旧数据、迁移中断/失败时回退旧读取路径、迁移后观察期内作为只读备份源；不再承接新写入。
- 回滚取舍：因旧格式不写入新数据，回滚到旧安装包时需同时还原 `nightsea.db` / Preferences / AssetStore 备份（或按发布方案回装旧包并恢复数据）；不能依赖旧格式自动包含新版本期间产生的数据。

**冻结不改（云端 / 跨设备 / 系统外部）**

- 8 张云同步表及 schema/列/墓碑/协议值：`playlists`、`songmeta`、`songfiles`、`songcovers`、`playlistmembers`、`blockedstates`（含 `blocked` 列）、`songlyrics`、`nasconnections`（含 `protocol='webdav'|'smb'|'dlna'`、`protocolConfig`、`hasPassword`、旧列迁移 `basePath→rootPath`、`deleted`）。
- 云端文件对象/路径：`context.cloudFileDir` 下 `audio/...`、`covers/...`、`cloud://` 前缀、`songfiles.cloudPath`、`songcovers.cloudPath`；本地云音频目录 `filesDir/cloud_library`、`cacheDir/cloud_audio` 也保持不变。
- 跨设备接续：`ContinuationSnapshot` 全部字段、`CONTINUE_SNAPSHOT_KEY`、`CONTINUE_SCHEMA_VERSION`、`onlineOnly`、`remoteProtocol`、`remoteConnectionId`、`remoteHost`/`remotePort`/`remoteRootPath`/`remoteUsername`/`remoteUseTls`/`remoteUdn` 及序列化格式。
- `webdav://` 持久化来源前缀（写入 `Song.sourcePath`/`sourceFolder`、去重/身份键，并进入接续快照 `sourcePath`）；因跨设备耦合冻结，不迁移为 `nas://`。
- 云同步本地控制键保持不变：`cloud_sync`、`cloud_sync_intent`、`cloudPendingUpload`、`cloudOrphanCleanupDoneV1`、`playlistCloudMigratedV2` 等。
- 系统/外部契约：Widget form `name`（`music_card` 等）、`form-card-ids/types/state.json`、`form-card-backdrop-*`、`default_cover_v2.png`/`default_cover_v1.png`；保留的 WebDAV 专用 `webdav_*` resource key、`PROTOCOL_WEBDAV`、`WebDav*` 源码。
- 上述项目若未来必须改动，须重新单独设计评审（含旧客户端/跨设备兼容、云端回滚与数据迁移方案），不在方案 B 执行。

**本轮允许的本地迁移范围（按风险从低到高）**

- **R3-L0（准备/基线）**：备份 `nightsea.db`、Preferences（`music_player` 等）；准备当前 schema 9 与更老 schema/Preferences 旧数据包；补齐本地迁移及云同步映射回归测试；标准门禁全绿。
- **R3-L1（核心：本地 RDB + Preferences `blocked_*`）**：
  1. `LOCAL_SCHEMA_VERSION` 9→10：新增本地 `blocklist_states`、`blocklist_ids` 表；事务内复制 `blocked_states`、`blocked_ids` 并校验行数与关键字段（`songKey`、`title`/`artist`/`album`/`durationSec`、`blocked`、`updatedAt`）；失败回滚事务并保留旧表读取，不得中断启动。
  2. `BlocklistRepository`/`BlocklistController` 本地读写改为“新表优先、旧表回退”；保留 `blocked` 列与 `BlocklistState.blocked` 布尔语义不变；**写入只写新表**，旧表不再承接新写入，仅保留一版作只读迁移源/失败回退，下一版本确认最低 schema ≥10 后清理。
  3. Preferences `blockedStates`/`blockedIds` → `blocklistStates`/`blocklistIds`：新旧键并存一版，读取新键优先、旧键回退，**写入只写新键（不回写/镜像旧键）**；损坏值沿用 `backupCorruptValue`；后续版本再清旧键。
  4. **云同步隔离**：云端读写层继续使用 `blockedstates`/`blocked` 字面量与 `sync_schema.json` 不变；本地改名不得改变云同步请求、合并、墓碑（`blocked=false`）与上传 payload；必须补云同步映射回归测试（云拉取 → 本地新表 → 云上传）。
- **R3-L2（可选本地项，需确认后做）**：
  - 运行期临时目录 `cacheDir/webdav`、`webdav-tab` → `nas`/`nas-tab`：新目录优先、旧目录回退，失败保留旧目录；不涉及用户数据。
  - AssetStore 本机别名 `nightsea.webdav.` → `nightsea.nas.`：仅本机密码，按本机连接 ID 枚举旧别名→复制/校验新别名→保留旧别名一版；新代码只写新别名，新别名优先、旧别名只读回退；失败保留旧密码路径；不涉及云表。
  - `folderUris`/`autoSyncFolderKeys` → `musicFolderUris`/`musicFolderAutoSyncKeys`：纯本地 Preferences 双读一版；若采用需确认不与 NAS 路径前缀/`webdav://` 混做（`autoSyncFolderKeys` 的值为 `dedupKey(uri)`，与 `webdav://` 耦合，当前冻结前提下建议保持原名）。
- **R3-L3（本地清理，Track B）**：最低支持版本达标后清理本地旧表、旧键、旧读取分支及传统 `runMigrations` 旧步骤；云端/跨设备旧契约按冻结清单永久保留，不做云端清理。

**验证与回滚（方案 B）**

- 验证重点：本地 schema 9→10 旧数据包升级、行数/字段/顺序校验；屏蔽/取消屏蔽本地与云端合并一致；Preferences 旧键兼容读取；旧表回退；全量门禁与单测；证据入 `.ai/evidence/`。
- 回滚：schema 升级后回滚旧安装包必须先还原 `nightsea.db` 备份；因不回写旧格式，回滚旧包还需还原 Preferences/AssetStore 备份（旧表/旧键仅保证迁移失败时新版本可回退旧读取，不代表旧版本能读到升级后新写入的数据）；本地迁移失败保持旧读取路径；每批独立 commit，失败用 `git revert`，不执行 `reset --hard`。
- 不要求：未升级旧客户端的云表/跨设备并行读写（因云表、接续、`webdav://` 均未改，天然保持兼容）。
> 状态（2026-12-20，范围确认）：经用户确认，本方案 **不做任何 blocked→blocklist 改名**（本地 `blocked_states`/`blocked_ids`、Preferences `blockedStates`/`blockedIds`、`blocked` 列/属性、云同步 `blockedstates`/`blocked` 列均保持原名，原 R3-L1 取消）；纳入跨设备接续 `ContinuationSnapshot.onlineOnly` → `remoteOnly`（保持 `CONTINUE_SCHEMA_VERSION=1`，新端双写 `remoteOnly`+`onlineOnly`、解析时 `remoteOnly` 优先回退 `onlineOnly`）、本地 `webdav://` → `remote://` 来源前缀迁移（`LOCAL_SCHEMA_VERSION` 9→10，备份表 `songs_remote_source_backup`，解析双读 `remote://`/`webdav://`，去重与接续匹配规范化）、全部 R3-L2 本地项（运行期临时目录 `remote`/`remote-tab`、AssetStore 别名 `nightsea.remote.`、folder Preferences/状态命名 `musicFolderUris`/`musicFolderAutoSyncKeys`）以及方案 2 纯代码改名 `Song.nasOnly`/UI `@Param nasOnly`/`MediaA11y` 参数/`SheetHostView` 派生方法 → `remoteOnly`（仅内存与代码符号，无持久化，无需版本升级兼容）。持久化前缀选 `remote://` 而非 `nas://`，避免后续功能扩展超出 NAS 范畴时再次迁移。云同步与其他冻结项保留原名不改。详见新增 §10。
---

## 10. R3 方案 B 实施计划（remote 系命名 + L2 + 方案 2，2026-12-20）

> 记录信息：当前日期时间 **2026-12-20 23:10:17 (+08:00)**；应用版本 **`versionName = "1.5.2"` / `versionCode = 1000023`**；build 号 **`buildVersion = "1"`**（均见 `AppScope/app.json5`）；代码基线 `HEAD = 663d6ee` + 本轮未提交改动。本计划已于 2026-12-20 实施完成并通过自动验证（见 §11.1 与 `.ai/evidence/` 日志）。

# R3 方案 B 实施计划（remote 系命名 + 方案 2 纯代码改名，含 L2 本地可选项）

## Goal

在**不做任何 blocked→blocklist 改名**、**不改云同步**、**其他冻结项保留原名**的前提下，完成：

1. **跨设备接续字段改名**：`ContinuationSnapshot.onlineOnly` → `remoteOnly`；保持 `CONTINUE_SCHEMA_VERSION = 1`，新端同时写 `remoteOnly` 与旧 `onlineOnly`（双写），解析时 `remoteOnly` 优先、缺失回退 `onlineOnly`（双读）。`CONTINUE_SNAPSHOT_KEY` 不变。
2. **`webdav://` → `remote://` 本地来源前缀迁移**：本地 `songs.sourcePath`/`songs.sourceFolder` 从 `webdav://` 改为 `remote://`（`LOCAL_SCHEMA_VERSION` 9→10）；新 NAS/远端导入写 `remote://`；解析器双读旧/新前缀；导入去重与接续匹配规范化；旧值备份到 `songs_remote_source_backup`。选用 `remote://` 而非 `nas://`，避免后续功能跳出 NAS 范畴时再次被迫迁移。
3. **纯代码改名（方案 2）**：`Song.nasOnly` 与所有 UI `@Param nasOnly`、`MediaA11y` 参数等 `nasOnly` 标识符统一改 `remoteOnly`，与 `ContinuationSnapshot.remoteOnly`、`remote://` 术语一致；`Song.nasOnly` 为仅内存字段，无持久化，无需 schema/版本升级兼容。
4. **R3-L2 全部本地可选项（统一 remote / musicFolder 命名）**：
   - 运行期临时目录 `cacheDir/webdav` → `cacheDir/remote`、`cacheDir/webdav-tab` → `cacheDir/remote-tab`（新目录优先、旧目录回退、清理两处残留）。
   - AssetStore 本机密码别名 `nightsea.webdav.<connectionId>` → `nightsea.remote.<connectionId>`（新别名优先、旧别名回退、旧值迁移校验、旧别名保留一版）。
   - 文件夹 Preferences 键与状态/host 命名：`folderUris` → `musicFolderUris`、`autoSyncFolderKeys` → `musicFolderAutoSyncKeys`（双读一版、只写新键；内存字段与 host 回调同步改名）。
5. **文档追加**：把本计划正文（不含 YAML frontmatter）追加到 `docs/legacy-naming-audit.md` 末尾，作为 `## 10. R3 方案 B 实施计划（remote 系命名 + L2 + 方案 2，2026-12-20）`；保留文档原有 §1–§9 内容与审计记录，只在 §9.7 追加本次范围确认状态并新增 §10。

## Scope / Non-goals

**范围内**
- 接续：`ContinuationSnapshot` 双字段模型与归一化（新增 `remoteOnly`、保留 `onlineOnly` 兼容）、`ContinuationNasRules.fillNasSnapshotFields` 双写、`ContinuationController.apply` 改判 `remoteOnly`、`EntryAbility` 日志改用 `remoteOnly`、相关单测。
- 前缀：`common/RemoteSourcePrefix.ets` 新建、`NasDedup.parseNasSourceValue` 双读 `remote://` + `webdav://`、`NasPath.remoteKey` 返回 `remote://`、`NasImportRules.buildNasImportSource`（`logicalSourcePath`/`sourceFolder`/`identityKey`）写 `remote://`、`ImportController` 去重规范化、`ContinuationMatcher` 来源匹配规范化、`ImportSource.ets` 注释更新、相关单测。
- 本地 RDB 迁移（`SchemaVersion` 9→10）：`NightSeaDatabase` 新增 `songs_remote_source_backup` 备份表与 `migrateRemoteSourcePrefix(store)`（事务备份+重写、提交后校验、失败恢复并留待重试；旧值不删除）。
- 方案 2 纯代码改名：`Song.nasOnly` → `remoteOnly`；所有 `song.nasOnly`/`copy.nasOnly`/`target.nasOnly` 等引用；组件 `@Param nasOnly` → `@Param remoteOnly` 与父组件传参键；`common/MediaA11y.ets` 的 `songA11yLabel(..., nasOnly)` 参数改 `remoteOnly`；`SheetHostView` 派生方法 `actionSongNasOnly()`/`infoSongNasOnly()` → `actionSongRemoteOnly()`/`infoSongRemoteOnly()`；测试中 `nasOnly` 引用同步更新。
- L2-1 临时目录：`common/LocalStorageNamingRules.ets` 常量/映射；`NasImportController` 默认 `tempDirName='remote'`；`PlayerViewModel` 传 `'remote-tab'`；`NasDownloadController.tempDir()` 新目录优先/旧目录回退（重命名失败回退旧目录）；`cleanupStale()` 同时清理新/旧目录。
- L2-2 AssetStore 别名：`NasSecretStore` 改用 `nightsea.remote.` 为主别名，`save` 只写新别名，`has`/`load` 新别名优先→旧别名回退，`remove` 清理新旧别名，新增 `migrateLegacyAliases(ids)`（读旧→写新→校验→保留旧别名；失败保留旧密码路径）；`NasImportController` 加载/刷新连接时 best-effort 触发迁移。
- L2-3 文件夹键与命名：`MusicFolderListController`（`musicFolderUris` 新键优先、回退 `folderUris` 与旧 `folderUri`，只写新键）、`MusicFolderAutoSyncScheduler`（`musicFolderAutoSyncKeys` 新键优先、回退 `autoSyncFolderKeys`，只写新键）、`PlayerViewModel`/`LibraryHosts`/`ImportController`/`MusicFolderSyncController`/`MusicFolderAutoSyncScheduler`/`SettingsSheets`/`SettingsSections` 的状态字段与 host 命名同步改为 `musicFolderUris`/`musicFolderAutoSyncKeys` 及对应访问器；相关单测更新。
- 更新 `docs/legacy-naming-audit.md`：追加计划正文为 §10，并在 §9.7 追加范围确认状态（不删既有内容）；更新 `.ai/state.md` 记录。

**非目标（严格不改）**
- **不做任何 blocked→blocklist 改名**：本地表 `blocked_states`、`blocked_ids`；Preferences 键 `blockedStates`、`blockedIds`；列/属性 `blocked`；`BlocklistRepository.ets`、`LibraryStorageService.ets`、`BlocklistController.ets`、`BlocklistSongsStore.ets`、`LibraryStorageAccess.ets` 不改；原 R3-L1 全部取消。
- **云同步全部不改**：`entry/src/main/ets/service/cloud/**`、`service/CloudTableSyncService.ets`、`service/SchemaSql.ets`、`resources/rawfile/arkdata/schema/sync_schema.json`、`cloud_sync*` 控制键、`blockedstates` 云表与 `blocked` 云列、`cloud_sync_table_blockedstates` 等。
- **其他冻结项全部保留原名**：协议值 `webdav`/`smb`/`dlna` 与 `remoteProtocol`、`PROTOCOL_WEBDAV`、`WEBDAV_DISCOVERY_ORDER_PREFIX`、WebDAV 专用资源 key 与 `WebDav*` 文件/符号、`filesDir/cloud_library`/`cacheDir/cloud_audio`、云端 `audio/`/`covers/`/`cloud://`/`songs.*.cloudPath`、Widget form `name`/`form-card-*`/默认封面文件、`CONTINUE_SNAPSHOT_KEY`、`CONTINUE_SCHEMA_VERSION`、接续 `remote*` 字段名（保留）、`Song.id`/`SongKey`/`meta:`/`v1:`/`contentHash`。
- **不重命名其它现有 NAS 代码符号/表名**：`NasConnection`、`Nas*` 类/文件名（`NasDedup`/`NasPath`/`NasImportRules`/`ContinuationNasRules` 等）、`nasconnections` 表、`parseNasSourceValue` 函数名、`showNasBadge`/`hasActiveNasDownload`、资源 key `nas_playback_a11y` 均不改（方案 2 只改 `nasOnly` 标识符）。
- 云端/共享契约：`remoteProtocol` 值仍为 `webdav`/`smb`/`dlna`；接续 `remote*` 字段名不改。
- 不改 UI 布局/资源/权限/导航；不自动 `git commit`。

## Current State And Constraints

- `LOCAL_SCHEMA_VERSION = 9`（[SchemaVersion.ets](entry/src/main/ets/service/SchemaVersion.ets)）；`NightSeaDatabase.runMigrations(store, from)` 按 `from < N` 顺序迁移，全部 `ok` 才写版本；`CREATE_TABLES` 幂等建表；blocked/blocklist 相关表与重建逻辑保持不动。
- 接续：[ContinuationSnapshot.ets](entry/src/main/ets/model/ContinuationSnapshot.ets) 有 `onlineOnly` 与 `ensureContinuationSnapshotDefaults()`；[EntryAbility.ets](entry/src/main/ets/entryability/EntryAbility.ets) `handleContinueWant()` 严格校验 `schemaVersion === CONTINUE_SCHEMA_VERSION`（=1）后归一化；[ContinuationController.ets](entry/src/main/ets/viewmodel/controllers/ContinuationController.ets) `apply()` 判 `snapshot.onlineOnly`；[ContinuationNasRules.ets](entry/src/main/ets/viewmodel/controllers/ContinuationNasRules.ets) `fillNasSnapshotFields()` 设 `snapshot.onlineOnly = true`、`buildNasContinuationSong()` 设 `song.nasOnly = true`。
- 前缀：`NasPath.remoteKey()` 返回 `webdav://<id><path>`；`NasImportRules.buildNasImportSource()` 用 `remoteKey` 写 `logicalSourcePath`（`identityKey = dedupKey(logicalSource)`）并硬编码 `sourceFolder = webdav://<id><rootPath>`；`NasDedup.parseNasSourceValue()` 只认 `webdav://`；`ImportController.importSources()` 用 `dedupKey(song.sourcePath)` 建 `existingByKey`；`ContinuationMatcher.resolveIn()` 用 `dedupKey(snapshot.sourcePath)` 与 `dedupKey(song.sourcePath)` 比较；`NasImportRules.buildExistingDownloadKeys()` 用 `parseNasSourceValue`。本地 `songs` 表存 `sourcePath`/`sourceFolder`；云同步表不携带这两个字段。
- `nasOnly` 现状：`Song.nasOnly` 是**仅内存字段**（`model/Song.ets` 注释“仅内存：NAS 远端在线播放条目，不写入本地曲库”），`songs` 表/`SongNormalize`/`SongRepository`/云表/Preferences/Widget 快照/接续快照均不持久化该字段，全仓无字符串字面量 `'nasOnly'`；引用约 76 处（main 约 30 文件）+ 测试 7 文件（`ContinuationMetadata.test`、`ContinuationNas.test`、`NasLibraryAdapter.test`、`NasPlaybackController.test`、`NasPlayback.test`、`NasUploadRules.test`、`UploadActionController.test`）；UI 组件 `@Param nasOnly` 位于 `SongRow`/`SongCard`/`SongInfoSheet`/`SongActionSheet`/`SongEntryView`/`PlayerTopBar`/`PlayerMenu`；`MediaA11y.songA11yLabel` 有参数 `nasOnly`。
- L2 现状：
  - 临时目录：`NasImportController` 构造参数默认 `tempDirName: string = 'webdav'`；`PlayerViewModel` 传 `'webdav-tab'`；`NasDownloadController.tempDir()` 直接 `${context.cacheDir}/${this.tempDirName}`；`cleanupStale()` 只清该目录；`NasDownloadService` 下载前 `ensureDir(request.tempDir)`。
  - AssetStore：`NasSecretStore.ALIAS_PREFIX = 'nightsea.webdav.'`，`aliasOf()` 拼接 `<prefix><connectionId>`；`save`/`has`/`load`/`remove` 均只用该别名；`NasConnectionRepository.save` 调 `save`、`passwordFor` 调 `load`、`removeSecret` 调 `remove`；`NasConnectionController.refreshPasswordStatuses` 调 `has`；`NasImportController.open()`/`refreshConnections()` 加载连接列表。
  - 文件夹键：`MusicFolderListController.loadAndMigrateMusicFolderUris()` 读 `folderUris`、回退旧单值 `folderUri`，写 `folderUris`；`MusicFolderAutoSyncScheduler` 常量 `AUTO_SYNC_FOLDER_KEYS_KEY = 'autoSyncFolderKeys'`，`loadKeys()` 读该键、`setEnabled()` 写该键；`PlayerViewModel` 有 `@Trace folderUris`、`@Trace autoSyncFolderKeys` 与 host 回调 `getFolderUris/setFolderUris/getAutoSyncFolderKeys/setAutoSyncFolderKeys`；`LibraryHosts`/`ImportController`/`MusicFolderSyncController`/`SettingsSheets`/`SettingsSections`/`SchedulerTimers.test.ets` 引用这些名字。
- `NasImportController.isSongCompleted/isSongImporting/isSongQueued/downloadProgressForSong` 比较的是 NAS 在线浏览歌曲的原始远端路径（如 `/Music/a.flac`），不受 `webdav://`/`remote://` 逻辑前缀影响。
- ArkTS 约束：纯逻辑抽纯函数 + hypium 单测；测试注册在 [List.test.ets](entry/src/test/List.test.ets)（当前基线全量单测 726 条）。工作区有大量前序未提交改动，**禁止 `git checkout`/`git reset --hard` 整文件回滚**，只做定点修改。

## Design

### A. 新建纯规则模块 `common/RemoteSourcePrefix.ets`
- `REMOTE_SOURCE_SCHEME = 'remote://'`、`LEGACY_REMOTE_SOURCE_SCHEME = 'webdav://'`。
- `hasLegacyRemoteSourceScheme(value: string): boolean`：`value.startsWith(LEGACY_REMOTE_SOURCE_SCHEME)`。
- `canonicalRemoteSourceValue(value: string): string`：以 `webdav://` 开头则替换为 `remote://` 前缀，其余原样返回（幂等）。

### B. 接续：`onlineOnly` → `remoteOnly`（保持 schemaVersion=1，双写双读）

**B1. `model/ContinuationSnapshot.ets`**
- 新增 `remoteOnly: boolean = false;`（放在 `playbackSpeed` 后、`remoteConnectionId` 前；注释“true 表示源端为远端流在线播放（NAS 在线/后续远端源）”）。
- 保留 `onlineOnly: boolean = false;`（注释为旧跨端兼容字段：与 `remoteOnly` 双写/双读，旧目标端仍读取；旧客户端退役后移除）。
- `ensureContinuationSnapshotDefaults(snapshot)` 归一化：
  ```ts
  const legacyOnlineOnly: boolean = typeof snapshot.onlineOnly === 'boolean' ? snapshot.onlineOnly : false;
  const nextRemoteOnly: boolean = typeof snapshot.remoteOnly === 'boolean' ? snapshot.remoteOnly : legacyOnlineOnly;
  snapshot.remoteOnly = nextRemoteOnly;
  snapshot.onlineOnly = nextRemoteOnly;
  ```
  `remoteOnly` 为 boolean 时优先；否则（旧快照无该字段）取旧 `onlineOnly` boolean；类型异常按 false；归一化后两字段一致。`CONTINUE_SCHEMA_VERSION` 保持 1、`CONTINUE_SNAPSHOT_KEY` 不变。不引入 `nasOnly` 字段。

**B2. 读写点**
- `ContinuationNasRules.fillNasSnapshotFields()`：同时设 `snapshot.remoteOnly = true; snapshot.onlineOnly = true;`。
- `ContinuationController.apply()`：`if (snapshot.remoteOnly)`。
- `EntryAbility.handleContinueWant()`：日志改用 `snapshot.remoteOnly ? 'true' : 'false'`（日志标签可改 `remote=`）；校验、解析与 `ensureContinuationSnapshotDefaults(snapshot)` 调用位置不变。

### C. `webdav://` → `remote://` 本地来源前缀迁移（schema 9→10）

**C1. 解析双读与新导入写新前缀**
- `common/NasDedup.ets`：从 `RemoteSourcePrefix.ets` 取常量；`parseNasSourceValue(value)` 同时接受 `remote://` 与旧 `webdav://`（先 `remote://` 再 `webdav://`，其余返回 `undefined`），`<id>/<path>` 校验与 `normalizeRemotePath` 不变；更新注释。函数名 `parseNasSourceValue` 保持不改。
- `common/NasPath.ets`：`remoteKey(connectionId, remotePath)` 返回 `` `${REMOTE_SOURCE_SCHEME}${connectionId}${normalizeRemotePath(remotePath)}` ``（`remote://...`）；更新注释。
- `service/nas/NasImportRules.ets`：`logicalSource = remoteKey(connection.id, entry.path)`；`source.sourceFolder = remoteKey(connection.id, connection.rootPath)`；`source.identityKey = MusicFolderService.dedupKey(logicalSource)`。
- `model/ImportSource.ets`：仅注释更新为 `remote://`（兼容旧 `webdav://`）。
- `viewmodel/controllers/ImportController.ets`：`importSources()` 构建 `existingByKey` 改为 `MusicFolderService.dedupKey(canonicalRemoteSourceValue(song.sourcePath))`。
- `viewmodel/controllers/ContinuationMatcher.ets`：`resolveIn()` 来源键比较两侧都先 `canonicalRemoteSourceValue(...)` 再 `dedupKey(...)`。

**C2. `SchemaVersion.ets` 与 `NightSeaDatabase.ets`（schema 9→10）**
- `LOCAL_SCHEMA_VERSION` 9→**10**。
- 新增 SQL 常量并加入 `CREATE_TABLES`：
  ```ts
  const CREATE_SONGS_REMOTE_SOURCE_BACKUP_SQL: string =
    'CREATE TABLE IF NOT EXISTS songs_remote_source_backup (' +
      'id TEXT PRIMARY KEY, sourcePath TEXT, sourceFolder TEXT, migratedAt INTEGER)';
  ```
- `runMigrations()` 在 `from < 9` 块之后追加 `if (from < 10 && ok) { if (!this.migrateRemoteSourcePrefix(store)) { ok = false; } }`。
- `migrateRemoteSourcePrefix(store): boolean`：
  1. 检查 `songs` 列包含 `id/sourcePath/sourceFolder`；否则 warn 返回 `false`。
  2. 读全部 `SELECT id,sourcePath,sourceFolder FROM songs ORDER BY rowid`，用 `canonicalRemoteSourceValue` 计算新值；仅收集 `sourcePath` 或 `sourceFolder` 以 `webdav://` 开头的变化行；记录迁移前总行数。无变化行→直接返回 `true`（不清已有备份表）。
  3. 事务内：`DELETE FROM songs_remote_source_backup`，受影响行**旧值**以 `ValuesBucket`（`id/sourcePath/sourceFolder/migratedAt=Date.now()`）`batchInsertSync` 到备份表；逐行 `store.updateSync({ 'sourcePath': newSourcePath, 'sourceFolder': newSourceFolder }, new relationalStore.RdbPredicates('songs').equalTo('id', id))`，累计更新行数必须等于受影响行数，否则抛错回滚。失败回滚、warn、返回 `false`（`songs` 保持旧值，双读可用）。
  4. 提交后校验（事务内查不到未提交表）：重读全部 `id,sourcePath,sourceFolder` 建 `Map`；确认总行数不变、所有值不再以 `webdav://` 开头、每条备份记录当前值等于 `canonicalRemoteSourceValue(旧值)`。失败→事务内按备份表写回旧值，warn 返回 `false`。
  5. 成功后 `Logger.info` 迁移行数；`songs_remote_source_backup` 保留一版（不参与云同步），留作观察/Track B 清理。
  6. 只改 `sourcePath`/`sourceFolder` 前缀，不改 `id`/`contentHash`/`filePath`/`cloudPath` 等；非 `webdav://` 值（`file://`、空串、在线远端歌曲的原始远端路径等）不动；迁移幂等。

### D. 纯代码改名（方案 2）：`nasOnly` → `remoteOnly`

- **无需数据迁移/版本升级兼容**：`nasOnly` 仅出现在内存字段与代码参数（已核对 songs 表/云表/Preferences/AssetStore/Widget/接续快照均不持久化，无字符串字面量 `'nasOnly'`）。
- **`model/Song.ets`**：`nasOnly: boolean = false;` → `remoteOnly: boolean = false;`；注释保留“仅内存：远端在线播放条目，不写入本地曲库”。
- **全部引用点**（`song.nasOnly`、`current.nasOnly`、`target.nasOnly`、`copy.nasOnly`、`onlineSong.nasOnly` 等）改为 `.remoteOnly`：
  - `viewmodel/PlayerViewModel.ets`、`viewmodel/NasPlaybackQueue.ets`、`viewmodel/controllers/CloudBadgeController.ets`、`CoverController.ets`、`ContinuationController.ets`、`ContinuationMetadataController.ets`（`copy.nasOnly = song.nasOnly` → `copy.remoteOnly = song.remoteOnly`）、`ContinuationNasRules.ets`（`buildNasContinuationSong` 设 `song.remoteOnly = true`）、`LyricsCloudSyncBridge.ets`、`LyricsController.ets`、`LyricsLocalFiles.ets`、`LyricsOnlineSearch.ets`、`NasPlaybackController.ets`、`SongShareExportController.ets`。
  - `service/AudioService.ets`、`service/nas/NasUploadRules.ets`。
  - `pages/Index.ets`（`nasOnly: this.vm.isNasPlayback()` 传参 → `remoteOnly:`）、`pages/index/IndexScrollController.ets`、`pages/index/IndexSheetRouter.ets`、`pages/index/NasLibraryAdapter.ets`、`pages/index/SongActionController.ets`、`pages/index/components/CategoryDetailView.ets`、`pages/index/components/SongEntryView.ets`、`pages/index/sheets/SongActionSheet.ets`、`pages/index/sheets/SheetHostView.ets`（`actionSongNasOnly()`/`infoSongNasOnly()` 派生方法改 `actionSongRemoteOnly()`/`infoSongRemoteOnly()`；`nasOnly:` 传参键改 `remoteOnly:`）。
- **组件 `@Param nasOnly` → `@Param remoteOnly`**（含父组件传参键）：`components/SongRow.ets`、`SongCard.ets`、`SongInfoSheet.ets`、`PlayerTopBar.ets`、`PlayerMenu.ets`、`SongEntryView.ets`、`SongActionSheet.ets`、`SheetHostView.ets`、`CategoryDetailView.ets`、`Index.ets`；`songA11yLabel(..., this.nasOnly)` 调用同步。
- **`common/MediaA11y.ets`**：`songA11yLabel` 参数 `nasOnly: boolean = false` → `remoteOnly: boolean = false`，函数体 `remoteOnly ? I18n.t('nas_playback_a11y') : ''`（资源 key `nas_playback_a11y` 不改）。
- **不改**：`showNasBadge`、`hasActiveNasDownload`、`Nas*` 类/文件名、资源 key；`ContinuationNasRules` 中快照字段与非 `nasOnly` 名不变。
- **测试**：7 个测试文件中 `song.nasOnly`/`copy.nasOnly` 等改 `remoteOnly`（`ContinuationMetadata.test`、`ContinuationNas.test`、`NasLibraryAdapter.test`、`NasPlaybackController.test`、`NasPlayback.test`、`NasUploadRules.test`、`UploadActionController.test`）；`ContinuationNas.test` 的 `makeOnlineSnapshot` 同时设 `snapshot.remoteOnly = true`、`snapshot.onlineOnly = true`。

### E. R3-L2 本地可选项

**E1. 新建纯规则模块 `common/LocalStorageNamingRules.ets`**
- 临时目录：`REMOTE_TEMP_DIR_NAME = 'remote'`、`REMOTE_TAB_TEMP_DIR_NAME = 'remote-tab'`、`LEGACY_TEMP_DIR_NAME = 'webdav'`、`LEGACY_TAB_TEMP_DIR_NAME = 'webdav-tab'`；`legacyTempDirName(tempDirName): string`（`'remote'`→`'webdav'`、`'remote-tab'`→`'webdav-tab'`、其它→`''`）。
- AssetStore 别名：`REMOTE_SECRET_ALIAS_PREFIX = 'nightsea.remote.'`、`LEGACY_SECRET_ALIAS_PREFIX = 'nightsea.webdav.'`；`remoteSecretAlias(connectionId): string`、`legacyRemoteSecretAlias(connectionId): string`。
- Preferences 键：`MUSIC_FOLDER_URIS_KEY = 'musicFolderUris'`、`LEGACY_FOLDER_URIS_KEY = 'folderUris'`、`LEGACY_FOLDER_URI_KEY = 'folderUri'`、`MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY = 'musicFolderAutoSyncKeys'`、`LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY = 'autoSyncFolderKeys'`。
- `pickPrefsRawValue(newRaw: string, legacyRaw: string): string`：新值非空优先，否则旧值。

**E2. 运行期临时目录（新目录优先、旧目录回退）**
- `NasImportController` 构造参数默认 `tempDirName: string = REMOTE_TEMP_DIR_NAME`（`'remote'`，替换 `'webdav'`）；`PlayerViewModel.ets` 传 `REMOTE_TAB_TEMP_DIR_NAME`（`'remote-tab'`，替换 `'webdav-tab'`）。
- `NasDownloadController.ets`（引入 `fileIo` 与规则）：
  - `tempDir(context)`：`next = ${context.cacheDir}/${this.tempDirName}`；`legacyName = legacyTempDirName(this.tempDirName)`；无映射返回 `next`。用 `fileIo.accessSync` 判断：新目录存在→返回 `next`；新目录不存在且旧目录存在→尝试 `fileIo.renameSync(legacy, next)`，成功返回 `next`，失败记录 `Logger.warn('Nas', ...)` 并返回旧目录路径（回退旧目录，保留旧目录）；两者都不存在→返回 `next`（下载前 `ensureDir` 创建）；访问检查异常→记录 warn 并返回 `next`。
  - `cleanupStale(context)`：分别对 `${context.cacheDir}/${this.tempDirName}` 与（若映射非空）`${context.cacheDir}/${legacyName}` 调用 `this.downloader.cleanupStale(...)`，清理新旧两处残留。
  - 其它下载/取消/队列逻辑不变；不涉及用户数据与 DB/Preferences。

**E3. AssetStore 密码别名（新别名优先、旧别名回退、迁移校验）**
- `NasSecretStore.ets`（引入规则常量/函数，移除本地 `ALIAS_PREFIX`）：
  - 内部按别名文本查询/写入：`newAlias = remoteSecretAlias(id)`（`nightsea.remote.<id>`）、`legacyAlias = legacyRemoteSecretAlias(id)`（`nightsea.webdav.<id>`）。
  - `save(connectionId, password)`：只写新别名（`asset.add` + `CONFLICT_RESOLUTION.OVERWRITE`，属性不变）。
  - `has(connectionId)`：先查新别名；true→true；false→查旧别名（true→true，false/空→false）；`ASSET_NOT_FOUND` 视为 false；其它查询错误记录 warn 返回 `undefined`（保持既有 `undefined` 语义）。
  - `load(connectionId)`：先读新别名（`ASSET_NOT_FOUND`/空→继续）；否则读旧别名；返回取到的 secret 文本；非 `ASSET_NOT_FOUND` 错误向上抛出（保留 `NasConnectionRepository.passwordFor` 的 catch 日志语义）。
  - `remove(connectionId)`：删除新别名与旧别名（各自忽略 `ASSET_NOT_FOUND`，其它错误记录 warn），避免残留旧密码。
  - 新增 `static async migrateLegacyAliases(connectionIds: string[]): Promise<void>`：对去重后的非空 id：若新别名已存在→跳过；否则读旧别名（`ASSET_NOT_FOUND`/空→跳过；其它错误 warn 并跳过）；读到非空旧密码→`save(id, password)`（写新别名）→ 回读新别名并校验与旧密码相等；成功/失败均**保留旧别名**（一版），失败记录 warn（旧别名仍在，`load` 回退可读）；任何异常只记录不抛出。
- 触发迁移：`NasImportController.open()`（`this.connections = this.repository.load(context)` 后）与 `refreshConnections()`（加载连接后）调用私有 `migrateSecretAliases(connections)`：收集非空 `id`，`NasSecretStore.migrateLegacyAliases(ids).catch((err: BusinessError) => Logger.warn('Nas', ...))`（best-effort，不阻塞 UI）。新连接保存走 `NasSecretStore.save` 只写新别名。

**E4. 文件夹 Preferences 键与状态/host 命名**
- `MusicFolderListController.ets`（引入 E1 键常量）：
  - `loadAndMigrateMusicFolderUris()`：先读 `musicFolderUris`；为空则回退读 `folderUris`；解析/去重逻辑保持；若从旧 `folderUris` 读到的有效列表→`saveMusicFolderList(list)` 前向写入新键（旧键保留不删）；新/旧均为空→继续现有 `folderUri` 单值迁移分支（写入新键 `musicFolderUris`，并如现有行为清空 `folderUri`）；解析失败沿用现有 `Logger.warn` 并返回 `[]`。
  - `saveMusicFolderList(list)`：只写 `musicFolderUris`（不写 `folderUris`）。
  - host 接口 `getFolderUris`/`setFolderUris` → `getMusicFolderUris`/`setMusicFolderUris`（接口定义与全部调用点）。
- `MusicFolderAutoSyncScheduler.ets`（引入 E1 键常量）：
  - `AUTO_SYNC_FOLDER_KEYS_KEY` 改为 `MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY`（`'musicFolderAutoSyncKeys'`）。
  - `loadKeys()`：读 `musicFolderAutoSyncKeys`；为空则回退读 `autoSyncFolderKeys`；解析/`dedupeFolderKeys` 逻辑不变；从旧键读到非空有效列表时 best-effort 写入新键；旧键保留不删。
  - `setEnabled()`：只写 `musicFolderAutoSyncKeys`。
  - host 接口 `getFolderUris`→`getMusicFolderUris`、`getAutoSyncFolderKeys`→`getMusicFolderAutoSyncKeys`、`setAutoSyncFolderKeys`→`setMusicFolderAutoSyncKeys`（接口定义与调用点）。
- 状态/host/引用改名（纯代码，不改行为）：
  - `PlayerViewModel.ets`：`@Trace folderUris`→`@Trace musicFolderUris`；`@Trace autoSyncFolderKeys`→`@Trace musicFolderAutoSyncKeys`；host 对象键 `getFolderUris/setFolderUris/getAutoSyncFolderKeys/setAutoSyncFolderKeys` → `getMusicFolderUris/setMusicFolderUris/getMusicFolderAutoSyncKeys/setMusicFolderAutoSyncKeys`；内部引用与启动日志同步。
  - `viewmodel/hosts/LibraryHosts.ets`：接口成员与实现映射全部改新名。
  - `ImportController.ets`、`MusicFolderSyncController.ets`：host 接口/调用改 `getMusicFolderUris`。
  - `pages/settings/SettingsSheets.ets`：`@Monitor('vm.musicFolderUris')`、`vm.musicFolderUris`、私有方法 `musicFolderUris()`。
  - `pages/settings/SettingsSections.ets`：`vm.musicFolderUris`。
  - `MusicFolderListControllerHost` / `MusicFolderAutoSyncHost` 接口成员改新名；`FolderSongCounts.ets` 局部参数名可保留（非持久化/状态字段）。

### F. 文档与状态
- `docs/legacy-naming-audit.md`：
  1. 在文件末尾追加本计划正文（去掉 YAML frontmatter 的 markdown 内容），新章节标题：`## 10. R3 方案 B 实施计划（remote 系命名 + L2 + 方案 2，2026-12-20）`；保留文档原有 §1–§9 全部内容，不删除/不改写既有审计记录；追加前确认文件以单个换行结尾，追加后运行 encoding 门禁防止乱码。
  2. 在 §9.7 末尾追加一条状态说明：2026-12-20 范围确认——不做任何 blocked→blocklist 改名（原 R3-L1 取消）；纳入接续 `onlineOnly→remoteOnly`（保持 `CONTINUE_SCHEMA_VERSION=1`，双写双读）、本地 `webdav://→remote://` 前缀迁移（schema 9→10，备份表 `songs_remote_source_backup`）、全部 R3-L2 本地项（临时目录 `remote`/`remote-tab`、AssetStore 别名 `nightsea.remote.`、folder 键/状态命名）与方案 2 纯代码改名 `Song.nasOnly`/UI `@Param nasOnly`→`remoteOnly`（仅内存，无持久化）；目标前缀选 `remote://` 以避免后续扩展超出 NAS 范畴时再次迁移；云同步与其他冻结项不改；详见新增 §10。
- `.ai/state.md`：收尾追加本次记录（改动、验证结果、待人工升级验证）。

## Key Files

| 文件 | 改动 |
|---|---|
| [docs/legacy-naming-audit.md](docs/legacy-naming-audit.md) | 追加本计划正文为 §10；§9.7 末尾追加范围确认状态（不删既有内容） |
| [entry/src/main/ets/common/RemoteSourcePrefix.ets](entry/src/main/ets/common/RemoteSourcePrefix.ets) | 新建：`remote://`/`webdav://` 常量、`hasLegacyRemoteSourceScheme`、`canonicalRemoteSourceValue` |
| [entry/src/main/ets/common/LocalStorageNamingRules.ets](entry/src/main/ets/common/LocalStorageNamingRules.ets) | 新建：临时目录/AssetStore 别名/folder Preferences 键常量与 `legacyTempDirName`、`remoteSecretAlias`、`legacyRemoteSecretAlias`、`pickPrefsRawValue` |
| [entry/src/main/ets/service/SchemaVersion.ets](entry/src/main/ets/service/SchemaVersion.ets) | `LOCAL_SCHEMA_VERSION` 9→10 |
| [entry/src/main/ets/service/NightSeaDatabase.ets](entry/src/main/ets/service/NightSeaDatabase.ets) | 新增 `songs_remote_source_backup` 建表 SQL 入 `CREATE_TABLES`；v10 分支与 `migrateRemoteSourcePrefix()` |
| [entry/src/main/ets/common/NasDedup.ets](entry/src/main/ets/common/NasDedup.ets) | `parseNasSourceValue` 双读 `remote://` 与 `webdav://` |
| [entry/src/main/ets/common/NasPath.ets](entry/src/main/ets/common/NasPath.ets) | `remoteKey` 返回 `remote://` |
| [entry/src/main/ets/service/nas/NasImportRules.ets](entry/src/main/ets/service/nas/NasImportRules.ets) | `logicalSourcePath`/`sourceFolder`/`identityKey` 使用 `remote://`；`song.remoteOnly` |
| [entry/src/main/ets/model/ImportSource.ets](entry/src/main/ets/model/ImportSource.ets) | 注释更新为 `remote://` |
| [entry/src/main/ets/viewmodel/controllers/ImportController.ets](entry/src/main/ets/viewmodel/controllers/ImportController.ets) | 去重键先 `canonicalRemoteSourceValue`；host 改 `getMusicFolderUris` |
| [entry/src/main/ets/viewmodel/controllers/ContinuationMatcher.ets](entry/src/main/ets/viewmodel/controllers/ContinuationMatcher.ets) | 来源路径两侧 `canonicalRemoteSourceValue` 后比较 |
| [entry/src/main/ets/model/ContinuationSnapshot.ets](entry/src/main/ets/model/ContinuationSnapshot.ets) | 新增 `remoteOnly`，保留 `onlineOnly`，双字段归一化 |
| [entry/src/main/ets/viewmodel/controllers/ContinuationNasRules.ets](entry/src/main/ets/viewmodel/controllers/ContinuationNasRules.ets) | `fillNasSnapshotFields` 双写 `remoteOnly`/`onlineOnly`；`buildNasContinuationSong` 设 `song.remoteOnly` |
| [entry/src/main/ets/viewmodel/controllers/ContinuationController.ets](entry/src/main/ets/viewmodel/controllers/ContinuationController.ets) | `apply()` 改判 `snapshot.remoteOnly`；`createSnapshot()` 判 `song.remoteOnly` |
| [entry/src/main/ets/entryability/EntryAbility.ets](entry/src/main/ets/entryability/EntryAbility.ets) | 日志改用 `snapshot.remoteOnly` |
| [entry/src/main/ets/model/Song.ets](entry/src/main/ets/model/Song.ets) | `nasOnly` → `remoteOnly`（仅内存字段） |
| 方案 2 其余引用文件：`PlayerViewModel.ets`、`NasPlaybackQueue.ets`、`CloudBadgeController.ets`、`CoverController.ets`、`ContinuationMetadataController.ets`、`LyricsCloudSyncBridge.ets`、`LyricsController.ets`、`LyricsLocalFiles.ets`、`LyricsOnlineSearch.ets`、`NasPlaybackController.ets`、`SongShareExportController.ets`、`AudioService.ets`、`MediaA11y.ets`、`Index.ets`、`IndexScrollController.ets`、`IndexSheetRouter.ets`、`NasLibraryAdapter.ets`、`SongActionController.ets`、`CategoryDetailView.ets`、`SongEntryView.ets`、`SongActionSheet.ets`、`SheetHostView.ets`、`SongRow.ets`、`SongCard.ets`、`SongInfoSheet.ets`、`PlayerTopBar.ets`、`PlayerMenu.ets` | `nasOnly` → `remoteOnly`（含 `@Param`/传参键/参数/派生方法 `actionSongNasOnly`→`actionSongRemoteOnly`、`infoSongNasOnly`→`infoSongRemoteOnly`） |
| [entry/src/main/ets/service/nas/NasImportController.ets](entry/src/main/ets/service/nas/NasImportController.ets) | 默认临时目录 `'remote'`；加载/刷新连接时触发 `migrateLegacyAliases` |
| [entry/src/main/ets/service/nas/NasDownloadController.ets](entry/src/main/ets/service/nas/NasDownloadController.ets) | `tempDir` 新目录优先/旧目录回退；`cleanupStale` 双目录清理 |
| [entry/src/main/ets/service/nas/NasSecretStore.ets](entry/src/main/ets/service/nas/NasSecretStore.ets) | `nightsea.remote.` 新别名优先/旧别名回退；`save` 只写新别名；`remove` 清两别名；新增 `migrateLegacyAliases` |
| [entry/src/main/ets/viewmodel/controllers/MusicFolderListController.ets](entry/src/main/ets/viewmodel/controllers/MusicFolderListController.ets) | `musicFolderUris` 双读+只写新键；host 改 `getMusicFolderUris/setMusicFolderUris` |
| [entry/src/main/ets/viewmodel/controllers/MusicFolderAutoSyncScheduler.ets](entry/src/main/ets/viewmodel/controllers/MusicFolderAutoSyncScheduler.ets) | `musicFolderAutoSyncKeys` 双读+只写新键；host 改 `getMusicFolderUris`/`getMusicFolderAutoSyncKeys`/`setMusicFolderAutoSyncKeys` |
| [entry/src/main/ets/viewmodel/PlayerViewModel.ets](entry/src/main/ets/viewmodel/PlayerViewModel.ets) | `'remote-tab'`；`@Trace musicFolderUris`/`musicFolderAutoSyncKeys` 与 host 键改名 |
| [entry/src/main/ets/viewmodel/hosts/LibraryHosts.ets](entry/src/main/ets/viewmodel/hosts/LibraryHosts.ets) | host 接口/映射改新名 |
| [entry/src/main/ets/viewmodel/controllers/MusicFolderSyncController.ets](entry/src/main/ets/viewmodel/controllers/MusicFolderSyncController.ets) | host 改 `getMusicFolderUris` |
| [entry/src/main/ets/pages/settings/SettingsSheets.ets](entry/src/main/ets/pages/settings/SettingsSheets.ets)、[SettingsSections.ets](entry/src/main/ets/pages/settings/SettingsSections.ets) | `vm.musicFolderUris` 引用与 `@Monitor` |
| [entry/src/test/LocalStorageNamingRules.test.ets](entry/src/test/LocalStorageNamingRules.test.ets) | 新建纯规则单测并注册 `List.test.ets` |
| [entry/src/test/NasDedup.test.ets](entry/src/test/NasDedup.test.ets)、[NasPath.test.ets](entry/src/test/NasPath.test.ets)、[NasImportRules.test.ets](entry/src/test/NasImportRules.test.ets)、[ContinuationMatcher.test.ets](entry/src/test/ContinuationMatcher.test.ets)、[ContinuationSnapshot.test.ets](entry/src/test/ContinuationSnapshot.test.ets)、[ContinuationNas.test.ets](entry/src/test/ContinuationNas.test.ets)、[SchedulerTimers.test.ets](entry/src/test/SchedulerTimers.test.ets)、`ContinuationMetadata.test.ets`、`NasLibraryAdapter.test.ets`、`NasPlaybackController.test.ets`、`NasPlayback.test.ets`、`NasUploadRules.test.ets`、`UploadActionController.test.ets` | 更新/新增前缀、接续双写双读、folder 键双读、`nasOnly`→`remoteOnly` 用例 |
| [.ai/state.md](.ai/state.md) | 记录范围与验证结果 |

**明确不改（只读校验）**：`service/storage/BlocklistRepository.ets`、`service/LibraryStorageService.ets`、`viewmodel/controllers/BlocklistController.ets`、`service/cloud/**`、`service/CloudTableSyncService.ets`、`service/SchemaSql.ets`、`resources/rawfile/arkdata/schema/sync_schema.json`、`resources/**/string.json`；`Nas*` 类/文件名、`nasconnections` 表、`parseNasSourceValue` 函数名、`showNasBadge`/`hasActiveNasDownload`、`nas_playback_a11y` 资源 key。

## Execution Sequence

1. 文档：把本计划正文（去掉 YAML frontmatter）追加到 `docs/legacy-naming-audit.md` 末尾，标题 `## 10. R3 方案 B 实施计划（remote 系命名 + L2 + 方案 2，2026-12-20）`；在 §9.7 末尾追加本次范围确认状态；不改动原有内容。
2. 新建 `common/RemoteSourcePrefix.ets`、`common/LocalStorageNamingRules.ets`。
3. 改 `SchemaVersion.ets`（→10）与 `NightSeaDatabase.ets`：新增 `CREATE_SONGS_REMOTE_SOURCE_BACKUP_SQL` 入 `CREATE_TABLES`、追加 `from < 10` 分支、实现 `migrateRemoteSourcePrefix()`；不触碰 blocked/blocklist 相关表与重建逻辑。
4. 改前缀相关：`NasDedup.ets`、`NasPath.ets`、`NasImportRules.ets`、`ImportSource.ets` 注释、`ImportController.ets`（去重规范化）、`ContinuationMatcher.ets`。
5. 改接续字段：`ContinuationSnapshot.ets`、`ContinuationNasRules.ets`、`ContinuationController.ets`、`EntryAbility.ets`。
6. 执行方案 2 纯代码改名（可独立分批）：`Song.ets` `nasOnly`→`remoteOnly`，同步 Main 约 30 文件与 7 个测试文件中的 `nasOnly` 引用、UI `@Param`/传参键、`MediaA11y` 参数、`SheetHostView` 派生方法；改名后全局 `grep -n "nasOnly" entry/src/main/ets entry/src/test` 必须 0 命中（资源 key `nas_playback_a11y` 不含该标识符，不受影响）。
7. 改 L2：
   - 临时目录：`NasImportController.ets` 默认 `'remote'`；`PlayerViewModel.ets` 传 `'remote-tab'`；`NasDownloadController.ets` 实现新目录优先/旧目录回退与双清理。
   - AssetStore：`NasSecretStore.ets` 新别名优先/旧别名回退/`remove` 清双别名/`migrateLegacyAliases`；`NasImportController.ets` 加载/刷新连接时 best-effort 触发迁移。
   - folder 键与命名：`MusicFolderListController.ets`、`MusicFolderAutoSyncScheduler.ets`、`PlayerViewModel.ets`、`LibraryHosts.ets`、`ImportController.ets`、`MusicFolderSyncController.ets`、`SettingsSheets.ets`、`SettingsSections.ets` 批量改名并同步 Preferences 双读/只写新键。
8. 更新/新增单测：
   - 新建 `LocalStorageNamingRules.test.ets` 并在 `List.test.ets` 注册：`remoteSecretAlias('c1')='nightsea.remote.c1'`、`legacyRemoteSecretAlias('c1')='nightsea.webdav.c1'`、`legacyTempDirName('remote')='webdav'`、`('remote-tab')='webdav-tab'`、`('other')=''`、`pickPrefsRawValue('new','old')='new'`/`('', 'old')='old'`/`('','')=''`、键常量值正确（`musicFolderUris`/`musicFolderAutoSyncKeys`/旧键名）。
   - `NasDedup.test.ets`：`parseNasSourceValue` 接受 `remote://connection-1/Music//album/song.flac` 与旧 `webdav://...`（含 root、畸形）；`RemoteSourcePrefix.canonicalRemoteSourceValue` 用例（legacy→remote、remote/file:///空串不变、幂等）。
   - `NasPath.test.ets`：`remoteKey('nas-1','/Music/Album/song.mp3')` 期望 `remote://nas-1/Music/Album/song.mp3`。
   - `NasImportRules.test.ets`：`buildNasImportSource` 期望 `sourceFolder='remote://connection-1/library'`、`logicalSourcePath='remote://connection-1/album/Song.flac'`；保留旧 `webdav://` 歌曲的 `buildExistingDownloadKeys` 用例。
   - `ContinuationMatcher.test.ets`：新增 `webdav://` 快照匹配 `remote://` 歌曲与反向用例（id/title/size/contentHash 不匹配以强制走来源键）。
   - `ContinuationSnapshot.test.ets` / `ContinuationNas.test.ets`：`makeOnlineSnapshot` 设 `remoteOnly=true` 且 `onlineOnly=true`；旧快照 `{"schemaVersion":1,"songId":"old","onlineOnly":true}` 归一化后双字段 true；仅 `remoteOnly:true` 归一化后 `onlineOnly=true`；异常类型均 false；`fillNasSnapshotFields` 断言双字段 true；原 `defaults_old_snapshot_nas_fields` 同步断言 `remoteOnly` 为 false；`song.nasOnly`→`song.remoteOnly`。
   - `SchedulerTimers.test.ets`：`makeFolderHost` 改用新 host 方法名；新增 `loadKeys` 双读测试（新键空时读旧 `autoSyncFolderKeys`、新键优先、`setEnabled` 只写 `musicFolderAutoSyncKeys`）。
   - 方案 2 涉及的 7 个测试文件 `nasOnly` → `remoteOnly`。
   - `SchemaVersion.test.ets`：补 `schemaAction(9, LOCAL_SCHEMA_VERSION) === SchemaAction.MIGRATE`。
9. 更新 `.ai/state.md` 记录。
10. 跑验证（见下），不过则修到通过；不要改云同步文件、blocklist 存储文件与无关文件。

## Verification

| 项 | 命令 / 做法 | 通过标准 |
|---|---|---|
| 文档追加检查 | `Select-String -Path docs\legacy-naming-audit.md -Pattern '## 10\. R3 方案 B 实施计划'`；查看文件末尾与 §9.7 状态行 | 新增 §10 存在且包含执行计划正文；§9.7 范围确认状态已追加；原 §1–§9 内容未删除/未改写；encoding 门禁（下方 gate 已含）0 乱码 |
| ArkTS 静态检查 | `devecocli check arkts <所有改动的 .ets 文件>`（PATH 上 1.3.4） | exit 0，0 errors |
| 工程门禁 | `powershell -NoProfile -ExecutionPolicy Bypass -File scripts\gate.ps1 > .ai\evidence\gate-r3-plan-b-remote.log 2>&1` | exit 0；check arkts 0 errors；lint Errors 0；build SUCCESSFUL（含 `Finished :entry:default@CompileArkTS`）；encoding/invalidation/schema/silent catch/V1-V2 全过 |
| 全量单测 | `$env:DEVECO_SDK_HOME='C:\Program Files\Huawei\DevEco Studio\sdk'` 后 `& 'C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat' --mode module -p module=entry@default -p product=default -p buildMode=debug test > .ai\evidence\unit-r3-plan-b-remote.log 2>&1` | exit 0，且 `entry/.test/default/intermediates/test/coverage_data/test_result.txt` 中 `Failure 0 / Error 0`、`Tests run` = 基线 726 + 本次新增用例数，新增用例全部 Success |
| 未改范围校验 | `git diff --name-only` 检查 `BlocklistRepository.ets`、`LibraryStorageService.ets`、`BlocklistController.ets`、`service/cloud/**`、`CloudTableSyncService.ets`、`SchemaSql.ets`、`sync_schema.json`、`string.json` 无 diff | 以上文件均无改动（无 blocked→blocklist、无云同步改动） |
| 残留命名复核 | `grep -n "remoteOnly" entry/src/main/ets` 仅出现在 `Song`/组件/接续相关/注释；`grep -n "nasOnly" entry/src/main/ets entry/src/test` **0 命中**；`grep -n "nas://"` 0 命中；`grep -n "webdav://"` 仅剩 `RemoteSourcePrefix`/`LocalStorageNamingRules` 兼容常量、注释与测试；`grep -n "cacheDir/webdav\|'webdav-tab'\|tempDirName"` 仅剩 `LocalStorageNamingRules` 兼容常量；`grep -n "nightsea.webdav."` 仅剩兼容常量/迁移；`grep -n "'folderUris'\|'autoSyncFolderKeys'"` 仅剩 `LocalStorageNamingRules`/兼容回退/注释 | 新代码路径不再产生/直写旧名；`nasOnly` 在 main/test 完全清除（`nas_playback_a11y` 资源 key、`showNasBadge`/`hasActiveNasDownload` 等不在此列） |
| 人工升级验证（交给用户，R3-L0） | 升级前备份 `nightsea.db` 与 Preferences（`music_player` 等），准备含 NAS 导入歌曲（`webdav://` 来源）、已保存 NAS 密码、已配置文件夹与逐文件夹自动同步开关的旧数据包覆盖安装 | schema 9→10 成功、`songs.sourcePath/sourceFolder` 变 `remote://` 且 `songs_remote_source_backup` 记录旧值；NAS 连接密码仍可用（新别名读取/迁移后旧别名保留）；旧文件夹列表与自动同步开关保持，写入新键；NAS 下载/导入正常（新临时目录 `remote`），旧临时目录残留被清理；NAS 在线歌曲显示/播放/下载徽标/分享/歌词/封面/无障碍播报无回归；旧/新设备接续双向可恢复；异常时还原备份回旧包 |

## Risks And Compatibility

- **接续跨版本**：`CONTINUE_SCHEMA_VERSION` 保持 1；新端必须双写 `onlineOnly` 与 `remoteOnly`；旧快照仅含 `onlineOnly` 时新端归一化可取到；旧字段待旧客户端退役后移除。旧端接收新端 `remote://` 快照时来源键匹配可能失败，仍可依赖 `contentHash`/`songId`/标题/大小兜底。
- **前缀迁移失败/重试**：失败不写 schema 版本（仍为 9），下次启动重试；双读/规范化保证旧值期间功能可用；校验失败按备份表恢复旧值；`songs_remote_source_backup` 保留一版后 Track B 清理。回滚旧包需同时还原 `nightsea.db` 与 Preferences 备份。
- **方案 2 纯代码改名**：`nasOnly` 无持久化、无版本兼容需求；风险主要是 ~30 文件/7 测试文件的引用遗漏与 `@Param` 传参点，由 `check arkts` 编译与 `grep -n "nasOnly"` 复核兜底；建议作为独立步骤/commit 执行，减少与数据迁移改动混在一起；`Song.remoteOnly`（内存在线条目）与 `ContinuationSnapshot.remoteOnly`（快照远端流标记）同名不同义，保留注释区分。
- **命名一致性**：`remote://`/`remoteOnly`/`remote`/`remote-tab`/`nightsea.remote.` 为中立命名；`NasConnection`、`Nas*` 文件/类、`nasconnections` 表、`parseNasSourceValue` 函数名等保留不改（纯代码符号后续可再统一）。
- **L2 临时目录**：仅缓存目录，重命名失败回退旧目录；`cleanupStale` 清理新旧两处；旧目录保留至下次清理成功，不影响用户数据。
- **L2 AssetStore**：旧别名保留一版；迁移失败保留旧密码路径（`load` 回退旧别名）；新保存只写新别名，`remove` 同时清理新旧别名；`has` 查询错误仍返回 `undefined`，不误判为空密码。
- **L2 文件夹键**：新版本只写 `musicFolderUris`/`musicFolderAutoSyncKeys`，旧键保留一版只读回退；从旧键读到有效值时前向写入新键；回滚旧包时旧键可能不包含新版本期间的变更，按方案 B 取舍。
- **云同步与 blocked/blocklist**：`blockedstates` 云表、本地同步镜像表、`blocked` 列、`blocked_states`/`blocked_ids`、`blockedStates`/`blockedIds` 均保持原名；cloud 表不携带 `sourcePath`/`sourceFolder`，本地改写不影响云同步。
- **前缀语义**：`remote://` 是逻辑来源键而非可访问 URL；`SongSourceService` 只对 `file://` 做权限处理；不改 `Song.id`/`SongKey`/`contentHash`/`v1:`。
- **ArkTS**：新增纯模块无 Kit 依赖；`NightSeaDatabase`/`NasSecretStore`/`NasDownloadController` 沿用现有 `relationalStore`/`asset`/`fileIo`/`BusinessError`/`Logger` 风格，不新增 `any`/`unknown`/结构类型。

## Rollback

工作区存在前序未提交改动，**禁止 `git checkout`/`git reset --hard` 整文件回滚**；按改动块定点还原：
1. 删除新建文件 `common/RemoteSourcePrefix.ets`、`common/LocalStorageNamingRules.ets`、`test/LocalStorageNamingRules.test.ets`，并从 `List.test.ets` 移除测试注册。
2. 文档：删除 `docs/legacy-naming-audit.md` 末尾追加的 §10 整节，并移除 §9.7 末尾追加的范围确认状态行（保留原有 §1–§9 内容）。
3. `SchemaVersion.ets` 还原 `LOCAL_SCHEMA_VERSION = 9`；`NightSeaDatabase.ets` 移除 `songs_remote_source_backup` SQL 及其 `CREATE_TABLES` 条目、`from < 10` 分支与 `migrateRemoteSourcePrefix()`。
4. `NasDedup.ets`/`NasPath.ets`/`NasImportRules.ets`/`ImportSource.ets`/`ImportController.ets`/`ContinuationMatcher.ets` 还原 `webdav://` 生成与直接 `dedupKey` 比较（`parseNasSourceValue` 一并恢复仅 `webdav://` 或保留双读不影响旧行为）。
5. `ContinuationSnapshot.ets`/`ContinuationNasRules.ets`/`ContinuationController.ets`/`EntryAbility.ets` 移除 `remoteOnly` 与双字段归一化，恢复 `onlineOnly` 单字段读写；相关单测还原/调整。
6. 方案 2 还原：`Song.ets` 及全部引用文件/测试将 `remoteOnly`（`nasOnly` 改名项）还原为 `nasOnly`（注意与接续快照 `remoteOnly` 无关，仅还原 `Song.nasOnly`/UI `@Param nasOnly`/`MediaA11y` 参数/`SheetHostView` 派生方法）。
7. L2 还原：
   - `NasImportController.ets` 默认 `tempDirName='webdav'`、移除迁移触发；`PlayerViewModel.ets` 传 `'webdav-tab'`；`NasDownloadController.ets` 恢复 `${cacheDir}/${tempDirName}` 与单目录清理。
   - `NasSecretStore.ets` 恢复 `ALIAS_PREFIX='nightsea.webdav.'` 单别名实现、移除 `migrateLegacyAliases`。
   - `MusicFolderListController.ets`/`MusicFolderAutoSyncScheduler.ets` 恢复旧 Preferences 键名（`folderUris`/`autoSyncFolderKeys`）与旧 host/状态命名；`PlayerViewModel.ets`/`LibraryHosts.ets`/`ImportController.ets`/`MusicFolderSyncController.ets`/`SettingsSheets.ets`/`SettingsSections.ets`/`SchedulerTimers.test.ets` 还原字段与 host 引用。
8. 若已跑过升级安装，需额外还原升级前备份的 `nightsea.db`、Preferences（含 `music_player`）及必要 AssetStore 数据（schema 10 不能由旧包直接降级读取；旧别名保留时可直接回退读取）。
9. 回滚后运行 `devecocli check arkts` + 全量单测，确认恢复基线（726 条全过、旧行为可用）。

---

## 11. 兼容代码清理指南（等老版本客户端全部退役后）

### 11.1 记录信息与当前验证状态

| 项 | 值 |
|---|---|
| 当前日期与时间 | 2026-12-20 23:10:17 (+08:00) |
| 版本号 | `versionName = "1.5.2"`，`versionCode = 1000023`（`AppScope/app.json5`） |
| build 号 | `buildVersion = "1"`（`AppScope/app.json5`） |
| 代码基线 | `HEAD = 663d6ee` + 本轮 R3 方案B（remote 系命名 + L2 + 方案2）未提交改动 |
| 自动验证 | `devecocli check arkts` 505 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-r3-plan-b-remote.log`）exit 0（lint Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测（`.ai/evidence/unit-r3-plan-b-remote.log`）`test_result.txt` Tests run 734 / Failure 0 / Error 0 / Pass 734 |
| 本轮兼容代码标记 | 源码中以 `版本兼容保留（后续删除）`、`版本兼容迁移（后续删除）`、`版本兼容：` 注释标记；可用 `grep -rn "版本兼容" entry/src/main/ets` 一次性检索 |
| 迁移自检加固修订 | 2026-12-20 23:24:52 (+08:00)：新增 DB 启动幂等自检（`NightSeaDatabase.CURRENT` 分支仍扫描并重写残留 `webdav://`，失败保留旧值下次重试）、`NasSecretStore.load()` 读旧别名成功时尽力自愈写新别名、歌曲信息面板连续点击歌曲名 5 次（相邻间隔 ≤1.5 秒）弹出只读设备迁移状态对话框（顶部显示“总结：迁移已完成/未完成/无法确认”、待处理项与旧键兼容说明，下方为明细）；同步修订 §11 清理原则（禁止假定迁移已执行、两步清理、直接跳版本验证） |
| 加固修订自动验证 | `devecocli check arkts` 8 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-r3-status-selfcheck.log`）exit 0（check arkts 507 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1 / Files checked 9；build SUCCESSFUL；encoding 636 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测（`.ai/evidence/unit-r3-status-selfcheck.log`）`test_result.txt` Tests run 742 / Failure 0 / Error 0 / Pass 742（含新增 `migration_status_rules` 8 条：5 条连击规则 + 3 条迁移总结归纳）；base/en_US `migration_status_*` 资源 28 键一致；`nasOnly`/`nas://` 0 命中 |

### 11.2 清理前置条件（必须全部满足）

> **核心原则：清理版不能假定迁移已经执行。** “旧客户端已退役”或“用户装过迁移版本”不等于数据已迁移：
> - 自动更新后用户可能从未启动过 App，schema 9→10 与旧 Preferences 键迁移从未运行；
> - 用户可能从很早的旧版本直接跨版本升级，需一步步补跑所有旧分支；
> - DB 打开/迁移可能持续失败（schema 停在 9 重试，或事务/校验失败保留旧值），旧 Preferences JSON 可能损坏导致新键未写入；
> - 新版本运行期间用户可能降级到旧包，旧包会回写 `webdav://`；再次升级后 schema 已是 10，旧 `from < 10` 分支不会重跑，旧前缀不会自动消失；
> - 用户可能从未打开 NAS 面板/下载，AssetStore 旧别名迁移未触发；软删除连接旧别名不会被 `migrateLegacyAliases` 覆盖。
>
> 因此：**清理版自身必须先执行幂等的旧格式迁移（DB 自检重写、Preferences 读旧写新、AssetStore 读旧回退+写新/迁移），只删除读取兜底；迁移写逻辑与旧表/旧键/旧别名要再晚一个版本才删除**。若确认已发布过带强制迁移的准备版且上述场景均已验证覆盖，才可缩短步骤，但“直接跨版本升级清理版”仍必须通过验证。

1. **老版本客户端全部退役**：应用市场/用户侧确认最低支持版本 ≥ 本轮发布版本（包含接续对端设备、未升级旧安装包均不再运行/发送旧快照/旧数据）。
2. **正式全量发布并稳定观察至少一个版本**：本轮版本已在应用市场全量发布且无回滚依赖；确认无需再回退到本轮之前版本。
3. **数据迁移已完成（不能只凭版本号判断）**：
   - 所有活跃设备都至少启动过一次带迁移/自检的版本，或直接升级到清理版时由清理版自身在本次启动完成迁移；
   - DB：`songs.sourcePath/sourceFolder` 无 `webdav://` 残留（旧 schema 9 数据包与“schema 已是 10 但残留旧前缀”的数据包都要验证）；日志无 `self-check failed` / `remote source prefix still legacy`；
   - Preferences：`musicFolderUris`/`musicFolderAutoSyncKeys` 已写入，或旧键为空/损坏已被安全处理；
   - AssetStore：所有可能被读取的活跃连接都能读到新别名 `nightsea.remote.<id>`（旧别名可保留仅清理代码）；`MigrationStatusService` 诊断对话框可现场核对上述各项。
4. **本机迁移完成**：AssetStore 旧别名 `nightsea.webdav.<id>` 下所有密码已成功复制到 `nightsea.remote.<id>` 并回读校验；旧文件夹/自动同步 Preferences 键已前向写入新键。
5. **备份**：清理不可逆；执行前备份 `nightsea.db`、Preferences（`music_player` 等）与必要的 AssetStore 凭据清单，记录版本号与时间；每批清理独立 commit，禁止 `git reset --hard`。
6. **发布节奏**：每批清理独立版本/独立 commit，递增 `versionCode`/`versionName`；清理后运行 `check arkts` + `gate.ps1` + 全量单测 + 旧数据升级冒烟。

### 11.3 按领域的兼容代码清理清单与方式

> 清理采用两步原则（各领域都按此执行）：
> - **Step 1 准备版**：保留全部兼容读写，同时强制启动自检迁移（DB `ensureRemoteSourcePrefixMigrated()`、Preferences 启动读旧写新、AssetStore 旧别名回退+迁移/自愈），保留迁移日志用于确认。
> - **Step 2 清理版**：**保留迁移写逻辑**（保证从任意旧版本直接跨版本升级的用户在本次启动先完成迁移），只删除读取兜底/规范化分支。
> - **Step 3 后续版本**：最低支持版本达到清理版且旧数据包直接升级清理版验证通过后，才删除迁移写逻辑、旧表、旧键、旧别名及自检代码。
>
> 建议清理顺序：接续 → 来源前缀（含 DB 备份表/迁移分支）→ 运行期临时目录 → AssetStore 密码别名 → 文件夹 Preferences 键。每清理一项即执行 11.4 的验证。

#### A. 跨设备接续（`onlineOnly` → `remoteOnly` 双写双读）

| 位置 | 需删除/简化的兼容代码 | 清理方式 |
|---|---|---|
| `entry/src/main/ets/model/ContinuationSnapshot.ets` | 字段 `onlineOnly`；`ensureContinuationSnapshotDefaults` 中 `legacyOnlineOnly`/`nextRemoteOnly` 旧字段回退逻辑（注释 `版本兼容保留（后续删除）`） | 删除 `onlineOnly` 字段与旧字段归一化；直接保留 `remoteOnly` 默认 `false` 与类型校验（`typeof snapshot.remoteOnly !== 'boolean'` 时置 false） |
| `entry/src/main/ets/viewmodel/controllers/ContinuationNasRules.ets` | `fillNasSnapshotFields` 中 `snapshot.onlineOnly = true;` 双写行 | 删除双写，只写 `snapshot.remoteOnly = true` |
| `entry/src/main/ets/entryability/EntryAbility.ets`、`ContinuationController.ets` | 无需删除逻辑（读取 `remoteOnly`，日志 `remote=`） | 确认不再引用 `onlineOnly` 后更新注释 |
| 单测：`ContinuationNas.test.ets`、`ContinuationSnapshot.test.ets` | 旧快照 `onlineOnly` 兼容断言（`normalizes_legacy_online_only_and_remote_only_fields`、`defaults_old_snapshot_nas_fields` 等） | 删除/改为仅 `remoteOnly` 用例；保留 “异常类型归一化为 false” 断言 |
| 源端写入策略 | `ContinuationSnapshot.ets` 序列化仍含 `onlineOnly` | 删除旧字段后，可评估把 `CONTINUE_SCHEMA_VERSION` 由 1 升为 2（旧端严格校验 `=== 1` 会拒绝 v2；仅在确认无旧端时执行）；`CONTINUE_SNAPSHOT_KEY` 永不清理 |
| 清理后复核 | — | `grep -rn "onlineOnly" entry/src/main/ets entry/src/test` 应为 0（历史文档/审计记录除外） |

#### B. `webdav://` → `remote://` 本地来源前缀（schema 9→10 兼容）

| 位置 | 需删除/简化的兼容代码 | 清理方式 |
|---|---|---|
| `entry/src/main/ets/common/RemoteSourcePrefix.ets` | `LEGACY_REMOTE_SOURCE_SCHEME`、`hasLegacyRemoteSourceScheme`、`canonicalRemoteSourceValue` 的旧前缀分支（均已注释 `版本兼容保留（后续删除）`） | 保留 `REMOTE_SOURCE_SCHEME = 'remote://'`；删除旧常量/旧判断函数与 `canonicalRemoteSourceValue`（其所有调用点同时简化回直接比较） |
| `entry/src/main/ets/common/NasDedup.ets` | `parseNasSourceValue` 中 `value.startsWith(LEGACY_REMOTE_SOURCE_SCHEME)` 分支（注释 `版本兼容保留（后续删除）`） | 只保留 `remote://` 分支；畸形值返回 `undefined` 逻辑不变 |
| `entry/src/main/ets/viewmodel/controllers/ImportController.ets` | `existingByKey` 的 `MusicFolderService.dedupKey(canonicalRemoteSourceValue(song.sourcePath))`（注释 `版本兼容：`） | 简化为 `MusicFolderService.dedupKey(song.sourcePath)` |
| `entry/src/main/ets/viewmodel/controllers/ContinuationMatcher.ets` | 来源键比较两侧 `canonicalRemoteSourceValue(...)` 调用（注释 `版本兼容：`） | 简化为直接 `MusicFolderService.dedupKey(snapshot.sourcePath)` / `dedupKey(song.sourcePath)` |
| `entry/src/main/ets/service/NightSeaDatabase.ets` | `CREATE_SONGS_REMOTE_SOURCE_BACKUP_SQL` 常量与 `CREATE_TABLES` 条目；`runMigrations` 的 `if (from < 10)` 分支；`migrateRemoteSourcePrefix()`、`verifyRemoteSourcePrefixMigration()`、`restoreRemoteSourcePrefixBackup()` 方法；`LEGACY_REMOTE_SOURCE_GLOB` 常量；`init()` 的 `SchemaAction.CURRENT` 分支中 `ensureRemoteSourcePrefixMigrated()` 调用与方法本身；诊断只读方法 `countLegacyRemoteSourceRows()`/`countRemoteSourceBackupRows()`（均注释 `版本兼容...`） | 1) **Step 2 清理版**：删除读取兜底（`RemoteSourcePrefix` 旧分支、`NasDedup.parseNasSourceValue` 旧分支、`ImportController`/`ContinuationMatcher` 的 `canonicalRemoteSourceValue` 调用），**保留** `from < 10` 迁移、`migrateRemoteSourcePrefix` 与 `CURRENT` 分支的 `ensureRemoteSourcePrefixMigrated()` 自检，确保直接跨版本升级先迁移；同时删除诊断旧前缀/备份表统计（`legacySongRows`/`backupRows` 字段与 `migration_status_legacy_rows`/`migration_status_backup_rows` 文案）；2) 先确认 `songs` 表无 `webdav://` 残留且所有用户已过 schema 10；3) **Step 3** 在新的 schema 版本（如 10→11）新增清理迁移：`DROP TABLE IF EXISTS songs_remote_source_backup`；4) 删除备份表建表 SQL、旧迁移分支、三个迁移/校验/恢复方法、自检方法与 `CURRENT` 分支调用、上述诊断只读方法与 `v9→v10` 兼容常量（`LEGACY_REMOTE_SOURCE_SCHEME` 等）；`SchemaVersion.ets` 版本相应递增并更新 `SchemaVersion.test.ets` 断言，`getStoredSchemaVersion()` 可保留 |
| 单测：`NasDedup.test.ets`、`NasImportRules.test.ets`、`ContinuationMatcher.test.ets`、`NasPath.test.ets` | 旧 `webdav://` 解析/规范化/下载来源键/跨前缀匹配用例（`parses_nas_source_with_legacy_webdav_prefix`、旧歌曲 `buildExistingDownloadKeys` 用例、`matches_source_path_across_legacy_and_remote_prefixes` 等） | 保留 `remote://` 断言与 `remoteKey` 新前缀断言；删除旧前缀兼容用例 |
| 备注 | `NasPath.remoteKey()` 保留 `remote://` 输出，无需回退；`NasImportController.isSongCompleted/...` 比较的是在线浏览原始远端路径，无兼容代码 | — |
| 清理后复核 | — | `grep -rn "LEGACY_REMOTE_SOURCE_SCHEME\|webdav://\|canonicalRemoteSourceValue\|songs_remote_source_backup" entry/src/main/ets entry/src/test` 仅剩协议专用/文档/测试说明（目标为 0 兼容命中） |

#### C. 运行期临时目录（`webdav`/`webdav-tab` → `remote`/`remote-tab`）

| 位置 | 需删除/简化的兼容代码 | 清理方式 |
|---|---|---|
| `entry/src/main/ets/common/LocalStorageNamingRules.ets` | `LEGACY_TEMP_DIR_NAME`、`LEGACY_TAB_TEMP_DIR_NAME`、`legacyTempDirName()`（注释 `版本兼容保留（后续删除）`） | 删除旧目录常量与映射函数；保留 `REMOTE_TEMP_DIR_NAME`/`REMOTE_TAB_TEMP_DIR_NAME` |
| `entry/src/main/ets/service/nas/NasDownloadController.ets` | `tempDir()` 中旧目录存在性检查/`fileIo.renameSync(legacy, next)`/失败回退与警告分支；`cleanupStale()` 中旧目录清理（注释 `版本兼容保留（后续删除）`） | `tempDir()` 简化为 `${context.cacheDir}/${this.tempDirName}`；`cleanupStale()` 只清理新目录；移除不再需要的 `fileIo` 导入（若仅用于此处） |
| 单测：`LocalStorageNamingRules.test.ets` | `maps_temp_dirs_to_legacy_names` 中旧名/空名称断言 | 改为仅断言新目录名；删除 `legacyTempDirName` 导入与调用 |
| 数据清理 | 设备缓存目录 `cacheDir/webdav`、`cacheDir/webdav-tab` | 无用户数据；可在升级后启动时或清理版本中一次性 `removeFile`/删除旧目录，随后移除代码分支 |
| 清理后复核 | — | `grep -rn "LEGACY_TEMP_DIR\|legacyTempDirName\|webdav-tab\|'webdav'" entry/src/main/ets entry/src/test` 应只剩协议专用项（如 `PROTOCOL_WEBDAV = 'webdav'`、`webdav://` 历史说明） |

#### D. AssetStore 密码别名（`nightsea.webdav.` → `nightsea.remote.`）

| 位置 | 需删除/简化的兼容代码 | 清理方式 |
|---|---|---|
| `entry/src/main/ets/common/LocalStorageNamingRules.ets` | `LEGACY_SECRET_ALIAS_PREFIX`、`legacyRemoteSecretAlias()`（注释 `版本兼容保留（后续删除）`） | 删除旧别名常量与函数；保留 `REMOTE_SECRET_ALIAS_PREFIX`/`remoteSecretAlias()` |
| `entry/src/main/ets/service/nas/NasSecretStore.ets` | `has()` 旧别名回退、`load()` 旧别名回退与读时自愈写新别名、`remove()` 清理旧别名、`migrateLegacyAliases()` 与 `migrateLegacyAlias()`、诊断用 `hasCurrentAlias()`/`hasLegacyAlias()`（多处注释 `版本兼容保留（后续删除）`） | **Step 2 清理版**仍保留旧别名回退+迁移/自愈（兜底直接跳版本或此前 `migrateLegacyAliases` 覆盖不到的历史连接，软删除连接 id 需纳入枚举）；确认所有活跃连接（含软删除/历史连接策略）新别名 `nightsea.remote.<id>` 已写入并回读一致后，删除回退/自愈/迁移方法与 `hasCurrentAlias()`/`hasLegacyAlias()`，诊断 `secretLegacyOnly` 字段与 `migration_status_secret_legacy` 旧别名计数同步移除；最终 `has`/`load`/`remove` 只操作 `remoteSecretAlias(id)` |
| `entry/src/main/ets/service/nas/NasImportController.ets` | `migrateSecretAliases()` 方法与 `open()`/`refreshConnections()` 中两处调用（注释 `版本兼容迁移（后续删除）`），以及不再使用的 `NasSecretStore` 导入 | 删除方法与调用；确认 `refreshConnections` 其余逻辑不变 |
| 数据清理 | 旧 AssetStore 条目 `nightsea.webdav.<connectionId>` | 先确认所有活跃连接的新别名 `nightsea.remote.<id>` 已存在且回读一致；枚举所有连接 id（含退役/软删除连接 id 时谨慎）后一次性 `asset.remove` 旧别名；若无法保证覆盖历史连接，可保留旧条目仅删代码（旧条目不再被读取）。禁止在未确认新别名可用前删除旧密码，避免用户重输 |
| 单测：`LocalStorageNamingRules.test.ets` | `builds_remote_and_legacy_secret_aliases` 中旧别名断言、`LEGACY_SECRET_ALIAS_PREFIX`/`legacyRemoteSecretAlias` 导入 | 仅保留新别名断言 |
| 清理后复核 | — | `grep -rn "nightsea.webdav.\|legacyRemoteSecretAlias\|migrateLegacyAlias" entry/src/main/ets entry/src/test` 应仅剩历史注释/文档 |

#### E. 文件夹 Preferences 键（`folderUris`/`autoSyncFolderKeys` → `musicFolderUris`/`musicFolderAutoSyncKeys`）

| 位置 | 需删除/简化的兼容代码 | 清理方式 |
|---|---|---|
| `entry/src/main/ets/common/LocalStorageNamingRules.ets` | `LEGACY_FOLDER_URIS_KEY`、`LEGACY_FOLDER_URI_KEY`、`LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY`、`pickPrefsRawValue()`（注释 `版本兼容保留（后续删除）`） | 删除旧键常量与双读 helper；保留新键常量 |
| `entry/src/main/ets/viewmodel/controllers/MusicFolderListController.ets` | 旧 `folderUris` 读取/回退/前向写入分支；更早单值 `folderUri` 一次性迁移分支（注释 `版本兼容保留（后续删除）`） | **Step 2 清理版**保留“新键为空→读旧键→写新键（并清空 `folderUri`）”的迁移写逻辑，保证直接跳版本先迁移；确认旧 Preferences 数据包直接升级清理版后新键已写入且内容一致，再在下一版删除旧键读取/回退与迁移分支，只读/写 `MUSIC_FOLDER_URIS_KEY`（`musicFolderUris`） |
| `entry/src/main/ets/viewmodel/controllers/MusicFolderAutoSyncScheduler.ets` | `loadKeys()` 中旧 `autoSyncFolderKeys` 读取、回退与前向写入分支（注释 `版本兼容保留（后续删除）`） | **Step 2 清理版**保留“新键为空→读旧键→写新键”的迁移写逻辑；确认旧 Preferences 直接升级清理版后已前向写入，再删除旧键读取/回退分支，只读/写 `MUSIC_FOLDER_AUTO_SYNC_KEYS_KEY`（`musicFolderAutoSyncKeys`） |
| 数据清理 | 旧 Preferences 键 `folderUris`、`folderUri`、`autoSyncFolderKeys` | 确认新键内容读取正常后，在清理版本的启动迁移中 `deleteSync` 三个旧键（或等下一次清理 schema 版本统一删除）；保留 `musicFolderUris`/`musicFolderAutoSyncKeys` 值；诊断中旧键存在性字段（`folderUrisLegacy`/`folderUriLegacy`/`autoSyncKeysLegacy`）与对应 `migration_status_*` 文案可同步移除 |
| 单测：`SchedulerTimers.test.ets`、`LocalStorageNamingRules.test.ets` | `folder_auto_sync_keys_dual_read_and_write_new_key` 中旧键回退断言；旧键常量断言 | 改为仅验证新键读写；删除旧键导入 |
| 清理后复核 | — | `grep -rn "LEGACY_FOLDER_URIS_KEY\|LEGACY_FOLDER_URI_KEY\|LEGACY_AUTO_SYNC_FOLDER_KEYS_KEY\|pickPrefsRawValue\|'folderUris'\|'folderUri'\|'autoSyncFolderKeys'" entry/src/main/ets entry/src/test` 应为 0（历史文档/审计记录除外） |

#### F. 不需要清理/不要误删的项

- **方案 2 改名（`Song.nasOnly`/UI `@Param nasOnly` → `remoteOnly`）无兼容代码**：属于纯代码改名，`grep -rn "nasOnly" entry/src/main/ets entry/src/test` 已 0 命中，无需清理步骤。
- **blocked→blocklist 全部未做（非兼容代码）**：本地 `blocked_states`/`blocked_ids`、Preferences `blockedStates`/`blockedIds`、`blocked` 列/属性、云同步 `blockedstates`/`blocked` 列、`cloud_sync_table_blockedstates` 均按当前命名长期保留，不纳入清理。
- **其他冻结项**：协议值 `webdav`/`smb`/`dlna`、`PROTOCOL_WEBDAV`、`WEBDAV_DISCOVERY_ORDER_PREFIX`、WebDAV 专用资源 key 与 `WebDav*` 文件、云/本地云文件目录、Widget/系统契约、`CONTINUE_SNAPSHOT_KEY`、接续其余 `remote*` 字段名、`Song.id`/`SongKey`/`meta:`/`v1:`/`contentHash` 等按 §9.7 永久保留，不是兼容代码。
- **NAS 代码符号**：`NasConnection`/`Nas*` 文件与类名、`nasconnections` 表、`parseNasSourceValue` 函数名等未改名项，非兼容分支；如需统一术语可另行纯代码重构，与本次兼容清理无关。
- **迁移状态诊断入口**（`SongInfoSheet` 连续点击歌名 5 次，`common/MigrationStatusRules.ets`/`service/MigrationStatusService.ets`）：隐藏只读诊断，用于现场核对 DB schema/旧前缀残留/备份表、新旧 Preferences 键、NAS 别名、临时目录与接续版本；不修改任何数据。各领域旧键/旧别名/备份表统计字段随对应领域清理一并删除（见 B/D/E 行），若后续不再需要可整体移除入口、服务与 `migration_status_*` 文案资源。

### 11.4 清理执行与验证流程（每批通用）

1. 记录当前版本号/时间/基线 commit 与备份文件位置；确认 §11.2 前置条件。
2. 按 §11.3 领域逐项删除兼容分支/常量/测试；同步更新相关注释（删除 `版本兼容...` 标记）。
3. 每批执行：
   - `devecocli check arkts <改动 .ets 文件>` → 0 errors；
   - `powershell -NoProfile -ExecutionPolicy Bypass -File scripts\gate.ps1 > .ai\evidence\gate-r3-cleanup-<batch>.log 2>&1` → exit 0（含 encoding/invalidation/schema/silent catch/V1-V2）；
   - 全量单测 → `entry/.test/default/intermediates/test/coverage_data/test_result.txt` `Failure 0 / Error 0`；
   - 按 §11.3 对应 `grep` 复核旧标识残留仅剩冻结项/历史文档；
   - 如需 DB 清理：先在旧数据包上验证 schema 升级与 `songs`/Preferences 数据完整、无丢失，再发布。
   - **直接跳版本/未触发场景专项验证**（每个清理版本必做）：准备旧 schema 9 数据包（含 `webdav://` 歌曲、旧 Preferences 键、旧 AssetStore 别名），**不先安装中间迁移版**，直接覆盖安装清理版并启动：
     - 日志确认启动迁移执行：`NightSeaDb` 含 `schema migrate 9 -> 10` 或 `remote source prefix migrated rows=` / `remote source prefix self-check migrated legacy rows`；若失败含 `self-check failed` 且旧值可读、下次启动重试；`Nas` 含 `migrate secret` / `self-heal legacy secret`；
     - 再测“schema 已是 10 但 `songs` 含 `webdav://`”（模拟降级旧包回写后再升级）：启动应走 `ensureRemoteSourcePrefixMigrated()` 自检并重写，备份表记录旧值；
     - 只启动清理版但从未打开 NAS/下载/设置页等懒迁移入口：确认启动阶段已强制迁移 DB、folder/autoSync 键，且旧密码仍可读取（读时自愈或迁移）；
     - 现场用诊断入口核对：歌曲更多菜单 → 歌曲信息 → 连续点击歌曲名 5 次（相邻间隔 ≤1.5 秒）→ 只读对话框显示 `旧前缀残留 0`、`迁移备份表` 符合预期、新旧键/别名/临时目录状态与预期一致；切歌/关闭面板后计数重置，慢速点击不触发。
4. 全部清理完成后，再次全仓检索：`grep -rn "版本兼容" entry/src/main/ets` 应为 0；残留的旧名字仅允许为 §11.3-F 的冻结项、协议专用项与历史审计文档。
5. 发布：递增 `AppScope/app.json5` 的 `versionCode`/`versionName`；清理为不可逆变更（清理后旧版本不能读取新版本数据/回退需依赖备份或 `git revert` + 数据备份）。
