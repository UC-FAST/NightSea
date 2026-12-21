# NightSea 会话状态

> 2026-12-15：本文件保留最近约 350 行记录；更早的 2660 行历史（含原顶部「当前任务」区块）
> 已原样归档至 `.ai/archive/state-before-2026-12-15.md`，未删除内容。

## 当前状态摘要（2026-12-15 质量收口）

- 基线提交：`54b9bef chore: snapshot workspace before quality cleanup`；后续切片提交：`30a25a3`（基线记录）、`eaa2901`（注释乱码 + 编码门禁）、`af6dd64`（全量 lint 清零 + gate 补强）、`3516fc3`（列表空白复核文档）、`99480cb`（PlayerViewModel 2b）、`a56fa43`（Host 接口拆分）。
- 当前验证基线：`devecocli build` exit 0；`check lint --incremental` 0 error（既有 16 warning / 1 suggestion）；V1/V2 / 失效层 / 静默 catch / schema / encoding 门禁全过（416 files）；单测 544/544；`scripts/gate.ps1` exit 0。
- 系统选择器列表空白：2026-12-15 用户人工复测已不复现（`linearGradientBlur` 已在既有重构删除；`GridSurface`/`ListSurface` 的 `fadingEdge` 保留为待观察项），本次未改 UI 代码。
- 环境注意：PATH 上的 `devecocli` 为 1.3.4（支持 `check arkts`/`check lint`）；`%APPDATA%\npm\devecocli.cmd` 为 1.3.0-stable（无 `check arkts`）；`gate.ps1` 直接调用 `devecocli`，不要改用 APPDATA 路径。
- 下一轮可选：`IndexAssembly`（1189 行）/ `CloudSyncService`（1565 行）/ `PlayerViewModel`（2640 行）继续收窄；详见已更新的 `docs/god-object-audit.md`「2026-12 更新」。
- 2026-12-15 潜在缺陷修复：9 个独立提交（`43ef31d` → `22cad24`）修复播放切换旧流、文件夹同步排序持久化、共享封面版本、UI 异步生命周期、云音频并发、AudioService 停止竞态、NAS 元数据资源/陈旧写入、歌单待删队列、云同步变更丢失；验证：`scripts/gate.ps1` exit 0，单测 550/550（+6 新增），全量 lint Errors 0（Warnings 21 / Suggestions 6 基线）。详见文末「潜在缺陷修复」。
- 2026-12-15 中低优先级缺陷修复：4 个独立提交（`3312c6b` → `e32d753`）修复标签切换封面暂停定时器、云同步中止 stopCloudSync 竞态、另存为歌词搜索取消当前播放歌词、导入超时/会话复位残留；验证：`scripts/gate.ps1` exit 0，单测 552/552（+2 新增），全量 lint Errors 0（Warnings 21 / Suggestions 6 基线）。详见文末「中低优先级缺陷修复」。
- 2026-12-15 Pura X 模拟器验证（本地曲库 + WebDAV，自动 UI）：`scripts/gate.ps1` exit 0；本地播放/歌词/seek/重启、文件夹同步排序持久化与移除回落、NAS 浏览/元数据封面/在线播放/下载导入、歌词另存为隔离（并发检索实测）、快速切标签/销毁重建、设置与旋转生命周期均通过；无应用级 ERROR/CRASH。云同步/投播/多设备及超时类路径未验证（模拟器无法登录华为账号）；详见文末「模拟器验证（Pura X，本地 + WebDAV）」。
- 2026-12-16 修复 NAS 元数据行不即时回显（`2cb65d3`）：新增 `LibraryViewState.nasMetadataRevision`（@Trace）并在元数据应用成功后自增，经 `LibraryPageView`→`CategoryDetailView`→`SongEntryView` 参数驱动原地更新行的参数重新求值；Pura X 模拟器复验首进根目录与 Music 往返均无需下拉刷新即时显示标题/歌手/封面。验证：`scripts/gate.ps1` exit 0，单测 552/552。详见文末「修复：NAS 元数据行即时回显」。
- 2026-12-16 新增「上传到 NAS」功能（`f879f30`）：歌曲更多菜单单首上传 + 多选管理栏批量上传；`NasUploadSheet` 选择已保存 NAS 连接并浏览/新建目录（MKCOL），仅上传本地音频原文件，同名自动追加 ` (1)` 重命名；`WebDavClient.put/createDirectory`、`WebDavUploadRules/Service/Controller` 与中英文案。验证：`scripts/gate.ps1` exit 0，单测 558/558；Pura X 模拟器完成单首/批量/新建文件夹/自动重命名（同目录多条）/进度/取消/返回层级验证。详见文末「新增功能：上传到 NAS」。
- 2026-12-16 播放页/歌词页右上角“更多”菜单增加「上传到 NAS」（`4895df1`）：`PlayerTopBar`/`PlayerMenu` 增加 `canUploadNas`/回调，`IndexAssembly.currentSongNasUploadable()` 仅在存在 NAS 连接且当前为本地可上传歌曲时显示，`IndexSheetRouter.uploadPlayerMenuNasSong()` 带入当前歌曲打开现有 `NasUploadSheet`；按用户要求取消测试，仅执行 `scripts/gate.ps1`（check arkts/lint/build/encoding 等静态门禁 exit 0），未运行单测与模拟器验证。

---

## 修复：SMB 网络切换后错误驱动自动重建会话（2026-12-21，已完成自动验证，待人工 UI 验收）

- 需求/现象：DLNA/WebDAV 切网并切回后仍能打开文件夹/在线播放，SMB 不行（SMB 复用长连接原生会话，网络切换后旧 socket 失效但无失效重建机制）。本次仅保证切回后新操作可用：不监听网络变化、不自动续播进行中的播放、不重试上传/改名/删除/新建目录及传输中途失败。
- 实现：
  - `common/SmbRules.ets`：新增 `isSmbSessionRetryableError(err)`（`NasError` 的 `NETWORK`/`TIMEOUT`/`PROTOCOL` 视为会话失效可重试一次，其余 false）。
  - `service/smb/SmbClient.ets`：拆分 `openSession()`；新增 `dropSession()`（关闭旧原生 handle、置 `handle=-1`、不置 `closed`）、`reconnectOnce()`、`reconnectSession()`（`reconnectTask` 合并并发重连）、`ensureSession()`（`handle<0` 时按需重连，上次重连失败后下次操作可再连）、`shouldReconnect()`；`connect()` 复用 `reconnectSession()`；`list()` 拆 `listOnce()` 并在可重试错误时 `reconnectSession()` 后重试一次；新增 `openReadWithRetry()`，`openStream()` 先 `ensureSession()` 再打开并在可重试错误时重连重试一次；`download()` 开头改 `ensureSession()`、打开远端文件改用 `openReadWithRetry()`（删除不再使用的 `target`/`remotePath` 局部变量）。`readStream`/`putFile`/`moveFile`/`createDirectory`/`deleteFile` 仍走原 `ensureConnected()` 不重试；未改 `SmbHttpBridge`/`SmbClientPool`/原生层（池内陈旧条目经 `openStream` 内部重连自愈）。
  - `test/SmbRules.test.ets`：新增 `retries_only_smb_session_failure_errors`（3 类可重试、11 类不可重试、非 NasError 返回 false）。
- 验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-smb-session-reconnect.log`）exit 0（check arkts 507 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 636 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`check lint --incremental`（`.ai/evidence/lint-smb-session-reconnect.log`）Errors 0；全量单测（`.ai/evidence/unit-smb-session-reconnect.log`）`test_result.txt` Tests run 743 / Failure 0 / Error 0 / Pass 743（基线 742 + 新增 1）。尚未 git commit。
- 待人工 UI 验收：① SMB 打开文件夹并播放/浏览过歌曲后，切走网络再切回原可用网络（不重启、不退出 NAS 浏览页）：直接点开另一文件夹/返回上级/下拉刷新，首个请求可能短暂等待（旧会话可能需等原生 15s 超时），随后自动重连并成功；② 重新点播 NAS 歌曲自动加载播放，若首播因等待超时先报错，再点一次应成功；③ 网络仍不可用时操作仍提示网络错误，网络恢复后再点即成功；④ 回归：SMB 密码错误仍走认证失败/登录框；稳定网络下浏览/在线播放/下载导入/上传到 NAS 无回归；取消/离开页面无崩溃；DLNA/WebDAV 不受影响；⑤ 已知不在范围：正在播放中途切网不会自动续播，需重新点播。

## 功能：R3 迁移加固 + 设备迁移状态诊断（2026-12-20 23:24 +08:00，已完成自动验证，待人工 UI/升级验收）

- 需求：降低“未启动迁移版本/未触发懒迁移/迁移失败/降级回写 → 清理版删除兼容代码导致旧数据不可读”的风险，并在 App 内提供当前设备迁移状态诊断。
- 实现：
  - `service/NightSeaDatabase.ets`：`init()` 的 `SchemaAction.CURRENT` 分支新增 `ensureRemoteSourcePrefixMigrated()`（表列检查→`SELECT ... GLOB 'webdav://*' LIMIT 1`→命中则复用 `migrateRemoteSourcePrefix()`，失败保留旧值下次重试，日志 `remote source prefix self-check migrated legacy rows` / `self-check failed`）；新增只读诊断方法 `getStoredSchemaVersion()`/`countLegacyRemoteSourceRows()`/`countRemoteSourceBackupRows()`（未打开/失败返回 -1）；新增 `LEGACY_REMOTE_SOURCE_GLOB` 常量。
  - `service/nas/NasSecretStore.ets`：`load()` 旧别名回退读到密码时尽力 `save()` 新别名（失败仅 warn，仍返回旧密码）；新增诊断查询 `hasCurrentAlias()`/`hasLegacyAlias()`。
  - 新建 `common/MigrationStatusRules.ets`：`MIGRATION_STATUS_TAP_COUNT=5`、`MIGRATION_STATUS_TAP_INTERVAL_MS=1500`、`advanceMigrationTapCount()`（首次/超时/非法输入重置为 1，相邻间隔内累加，第 5 次触发并清零）。
  - 新建 `service/MigrationStatusService.ets`：`DeviceMigrationStatus`、`collectDeviceMigrationStatus()`（只读采集 DB schema/旧前缀行/备份表、新/旧文件夹与自动同步 Preferences 键、活跃连接新/旧 AssetStore 别名统计、新旧临时目录存在性）、`formatDeviceMigrationStatus()`（多行文案）。
  - `components/SongInfoSheet.ets`：歌名 `Text` 增加 `.onClick` 5 连击检测；第 5 次弹只读 `showAlertDialog`（标题 `migration_status_title`、单按钮 `close`）；切歌/关闭面板/触发后重置计数；采集中防重复触发，异常/无 context Toast `migration_status_failed`。
  - 诊断总结（追加）：`MigrationStatusRules.ets` 新增 `MigrationSummaryState`/`MigrationSummaryInput`/`MigrationSummary`/`summarizeMigrationStatus()`（DB 读取失败→无法确认；schema 不一致/旧前缀残留>0/旧文件夹或自动同步键尚未写新键/仅旧密码别名>0→未完成；其余→已完成；旧配置键与新键并存属兼容保留，旧临时缓存不阻塞完成）；`MigrationStatusService.formatDeviceMigrationStatus()` 在明细前输出“总结：迁移已完成/未完成（含待处理项）/无法确认”与旧键兼容说明/旧缓存备注。
  - 资源：base/en_US `string.json` 新增 28 个 `migration_status_*` 键（中英键一致）。
  - `viewmodel/PlayerViewModel.ets`：`initFolderAndSourceState()` 补注释确认启动强制迁移 folder/autoSync 键（行为不变）。
  - 单测：新建 `test/MigrationStatusRules.test.ets`（8 条：5 条连击规则 + 3 条总结归纳：完成/未完成各待处理项/未知）并注册 `List.test.ets`。
  - 文档：`docs/legacy-naming-audit.md` §11 修订：§11.1 增加加固修订行与自动验证行；§11.2 明确“清理版不能假定迁移已执行”及未启动/直接跳版本/失败/降级回写/软删除场景；§11.3 引入 Step 1/2/3 两步清理原则并更新 B/D/E 清理方式与诊断字段清理；§11.3-F 增加诊断入口说明；§11.4 增加直接跳版本/未触发场景专项验证与日志关键字。
- 验证：`devecocli check arkts` 8 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-r3-status-selfcheck.log`）exit 0（check arkts 507 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1 / Files checked 9；build SUCCESSFUL；encoding 636 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测（`.ai/evidence/unit-r3-status-selfcheck.log`）`test_result.txt` Tests run 742 / Failure 0 / Error 0 / Pass 742（含 `migration_status_rules` 8 条）；base/en_US `migration_status_*` 各 28 键、diff 0；`nasOnly`/`nas://` 0 命中。尚未 git commit。
- 待人工/升级验收：① 歌曲更多菜单→歌曲信息，慢点歌名 4 次（相邻间隔 >1.5s）不弹；快速连点 5 次（相邻 ≤1.5s）弹“设备迁移状态”只读对话框，顶部先看总结（已完成/未完成+待处理项/无法确认）再看明细（DB schema 本地/已存、旧前缀残留、备份表、新旧文件夹/自动同步键、NAS 新旧别名、临时目录、接续 schema）；切歌/关闭面板后重新点不延续计数；复制/关闭按钮/信息行无回归；英文文案正确。② 旧 schema 9 数据包（含 `webdav://` 歌曲、旧 Preferences、旧 AssetStore 别名）覆盖安装启动：`songs` 全为 `remote://`、日志 `remote source prefix migrated` 或 `self-check migrated`；schema=10 且含 `webdav://` 时启动自检并备份旧值；自检失败保留旧值下次重试；旧文件夹/自动同步设置保留；旧密码可用且新别名写入。

## 功能：R3 方案B（remote 系命名 + L2 本地项 + 方案2 纯代码改名）（2026-12-20 23:10 +08:00，已完成自动验证，待人工升级验收）

- 范围决定：不做任何 blocked→blocklist 改名（本地 `blocked_states`/`blocked_ids`、Preferences `blockedStates`/`blockedIds`、`blocked` 列/属性、云同步 `blockedstates`/`blocked` 列均保持原名，原 R3-L1 取消）；云同步与其他冻结项（协议值/WebDAV 专用/云目录/Widget/`CONTINUE_SNAPSHOT_KEY`/`CONTINUE_SCHEMA_VERSION`/接续 `remote*` 字段名/`Song.id`/`SongKey`/`meta:`/`v1:`/`contentHash` 等）均保留原名。
- 实现：
  - 新版记录时间 2026-12-20 23:10:17 (+08:00)；版本 `versionName 1.5.2` / `versionCode 1000023` / `buildVersion 1`（`AppScope/app.json5`）。
  - 跨设备接续：`model/ContinuationSnapshot.ets` 新增 `remoteOnly`（保留旧字段 `onlineOnly` 双写双读兼容，`CONTINUE_SCHEMA_VERSION` 保持 1）；`ensureContinuationSnapshotDefaults()` 以 `remoteOnly` 优先、缺失回退 `onlineOnly` 并同步两字段；`ContinuationNasRules.fillNasSnapshotFields()` 双写；`ContinuationController.apply()`/`EntryAbility` 改读 `remoteOnly`；`ContinuationController.createSnapshot()` 判 `song.remoteOnly`。
  - 来源前缀：新建 `common/RemoteSourcePrefix.ets`（`remote://`、`webdav://` 兼容常量与 `canonicalRemoteSourceValue()`）；`NasDedup.parseNasSourceValue` 双读 `remote://` + 旧 `webdav://`；`NasPath.remoteKey()`/`NasImportRules.buildNasImportSource()` 输出 `remote://`；`ImportController` 去重键、`ContinuationMatcher` 来源匹配先规范化；`SchemaVersion.LOCAL_SCHEMA_VERSION` 9→10，`NightSeaDatabase` 新增 `songs_remote_source_backup` 备份表与 `migrateRemoteSourcePrefix()`（事务备份+重写+提交后校验+失败恢复/重试，旧值保留一版）；相关兼容分支均加 `版本兼容…（后续删除）` 注释。
  - 方案2 纯代码改名：`Song.nasOnly` → `remoteOnly`，同步 UI `@Param nasOnly`/传参键、`MediaA11y` 参数、`SheetHostView` 派生方法 `actionSongRemoteOnly`/`infoSongRemoteOnly` 及 7 个测试文件；`grep nasOnly` 全仓 main/test 0 命中；该字段仅内存不持久化，无需版本升级兼容。
  - L2 本地项：新建 `common/LocalStorageNamingRules.ets`；临时目录 `remote`/`remote-tab`（`NasImportController` 默认、`PlayerViewModel` 传参、`NasDownloadController` 新目录优先/旧目录重命名回退/双目录清理）；AssetStore 别名 `nightsea.remote.`（`NasSecretStore` 新别名优先/旧别名回退/`remove` 双清理/`migrateLegacyAliases` 读旧→写新→校验并保留旧别名；`NasImportController` 加载刷新连接时触发）；文件夹键与状态/host 命名 `musicFolderUris`/`musicFolderAutoSyncKeys`（`MusicFolderListController`、`MusicFolderAutoSyncScheduler` 双读一版只写新键并前向迁移；`PlayerViewModel`/`LibraryHosts`/`ImportController`/`MusicFolderSyncController`/`SettingsSheets`/`SettingsSections` 同步改名）。
  - 单测：新建 `test/LocalStorageNamingRules.test.ets` 并注册 `List.test.ets`；更新 `NasDedup`/`NasPath`/`NasImportRules`/`ContinuationMatcher`/`ContinuationNas`/`SchedulerTimers`/`SchemaVersion` 等用例（新增 8 条，总 734）。
  - 文档：`docs/legacy-naming-audit.md` §9.7 追加范围确认状态，新增 §10 实施计划正文与 §11 兼容代码清理指南（含当前日期时间 2026-12-20 23:10:17 +08:00、版本号、build号、自动验证结果、前置条件、按领域清理清单/步骤/复核关键字/不可逆与发布注意）。
- 验证：`devecocli check arkts` 74 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-r3-plan-b-remote.log`）exit 0（check arkts 505 files 0 errors；lint Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 633 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测（`.ai/evidence/unit-r3-plan-b-remote.log`，`test_result.txt` Tests run 734 / Failure 0 / Error 0 / Pass 734）；`nasOnly`/`nas://` 残留 0，旧前缀/旧键只存在于兼容常量/迁移/测试。尚未 git commit。
- 待人工升级验证：旧 schema 9 数据包（含 `webdav://` 来源歌曲、已保存 NAS 密码、文件夹与自动同步开关）覆盖安装后 schema 9→10 成功、`songs.sourcePath/sourceFolder` 变 `remote://` 且 `songs_remote_source_backup` 记录旧值；NAS 密码仍可用（新别名读取/迁移后旧别名保留）；文件夹列表与自动同步开关保持并写新键；NAS 下载/导入使用新临时目录 `remote` 且旧目录残留清理；NAS 在线歌曲显示/播放/下载徽标/分享/歌词/封面/无障碍播报无回归；旧/新设备接续双向可恢复；异常时还原 `nightsea.db`/Preferences/AssetStore 备份回旧包。

## 优化：播放页封面滑动切歌阈值比例 39% → 26%（2026-12-20，已完成自动验证，待人工 UI 验收）

- 需求：用户询问播放页滑动封面切歌阈值，要求将比例改为 26%，且仅作用于播放页封面，不影响迷你播放器与歌词页顶部标题。
- 实现：
  - `common/SwipeCommitRules.ets`：新增 `PLAYER_COVER_SWIPE_COMMIT_RATIO = 0.26`；新增 `effectiveSwipeRatio()`（非有限值或 ≤0 时回退 `SWIPE_COMMIT_RATIO`）；`swipeCommitThreshold(span, ratio = SWIPE_COMMIT_RATIO)` 与 `resolveSwipeStep(offsetX, span, ratio = SWIPE_COMMIT_RATIO)` 增加可选比例参数，默认仍为 39%，既有调用方行为不变。
  - `pages/index/components/RootOverlayView.ets`：导入 `PLAYER_COVER_SWIPE_COMMIT_RATIO`，`endCoverSwipe()` 改为 `resolveSwipeStep(this.swipeOffsetX, this.coverSwipeSpan(), PLAYER_COVER_SWIPE_COMMIT_RATIO)`；手势启动距离 16vp、最小阈值 24vp、动画/兜底时长均不变。RootOverlayView 同时承载播放页大封面与歌词页顶部小封面，统一按 26%；`MiniPlayer.ets` 与 `LyricsPage.ets` 标题仍按默认 39%。
  - `test/SwipeCommitRules.test.ets`：新增 2 条用例（`applies_player_cover_ratio_to_cover_span`、`resolves_player_cover_swipe_step_at_26_percent`），覆盖 300vp→78vp、24vp 下限、非法比例回退 39% 与边界/无效值。
- 验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-player-cover-threshold.log`）exit 0（check arkts 503 files 0 errors；lint Errors 0 / Suggestions 1 为既有 module.json5；CompileArkTS 重编译；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 exit 0（`.ai/evidence/unit-player-cover-threshold.log`，`test_result.txt` Tests run 726 / Failure 0 / Error 0 / Pass 726，含新增 2 条 `swipe_commit_rules` 均 Success）。尚未 git commit。
- 待人工 UI 验收：播放页封面左右拖动，达到约封面边长 26%（最小 24vp，如 300vp 封面约 78vp）松手切歌、未达阈值回弹；左滑下一首/右滑上一首正确；迷你播放器 44vp 封面与歌词页顶部歌名/歌手滑动仍按 39% 阈值无回归；封面点击进歌词、下滑收起、切歌推拉动画与快速连续滑动无异常。

## 优化：倍速入口行手势委托给底层 Swiper/PlayerPage/LyricsPage（2026-12-20，已完成自动验证，待人工 UI 验收）

- 需求/现象：播放页在倍速按钮同行区域横向滑动时，必须等手指离开屏幕才开始页面切换动画，不像其他区域跟手；用户询问原因并希望把这一区域手势托管给其他区域。
- 根因：倍速行位于 `Swiper` 外层 `PlayerDock`（zIndex 3），自身绑定 PanGesture 且只在 `onActionEnd` 调 `Index.switchPageFromDock()`→`pageNav.toPage()`，因此无跟手拖动；其他区域由 `Swiper` 原生滚动实时驱动 `onContentDidScroll` 与封面 morph。仅改 Row 透明不够，因 `PlayerDock` 控件层包装/根节点阻挡下层。
- 实现：
  - 新增 `components/PlayerSpeedEntryBar.ets`（`@ComponentV2`）：承载 PlaybackSpeedDial + Blank + 歌词按钮及其 `lyricsSlideOffset/morph` 动画、按压反馈/颜色/无障碍，根 Row 高 44vp（`PLAYER_SPEED_ENTRY_HEIGHT`）、`.hitTestBehavior(HitTestMode.Transparent)`，**不绑定任何 PanGesture/onClick/onTouch**，空白区域触摸直接透传底层。
  - `PlayerDock.ets`：非分栏倍速行、`SpeedEntryRowContent`、歌词按钮状态/方法/常量、`canCollapsePlayer/onPageSwipe/onSwipeDown`、`windowWidthVp/morph/active/onOpenLyricsMenu`、PageSwipeRules/PlayerDismissRules import 等全部移除；非分栏只渲染 `DockBody`，高度 `dockHeight() - 44vp`（紧凑保持全高），embedded 分支不变；导出 `PLAYER_SPEED_ENTRY_HEIGHT=44`、`PLAYER_DOCK_TOP_PADDING=8`、`playerDockBodyHeightVp()`。
  - `Index.ets`：PlayerDock 包装层 height/translate 改用 `dockBodyHeightVp()`，hitTest 可见时为 Default（仅覆盖控件主体）；新增独立透明 `PlayerSpeedEntryBar` 顶层图层（仅 `!sideBySide() && !isCompactScreen`），height 44、`position y:100%`、`translate y: -dockHeightVp() + PLAYER_DOCK_TOP_PADDING + (1-dockReveal)*DOCK_REVEAL_LIFT`、opacity/visibility/zIndex 3、hitTest 可见时 `Transparent`；删除 `switchPageFromDock()` 与旧 PlayerDock 回调传参。
  - 清理不再使用的 `common/PageSwipeRules.ets`、`test/PageSwipeRules.test.ets` 与 `List.test.ets` 注册（单测 669→666）。
- 验证：`devecocli check arkts` 5 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-speed-row-delegate.log`）exit 0（check arkts 480 files 0 errors；lint Issues 20 / Errors 0；encoding 600 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过；build SUCCESSFUL）；全量单测 exit 0（`.ai/evidence/unit-speed-row-delegate.log`，`test_result.txt` Tests run 666 / Failure 0 / Error 0 / Pass 666）。尚未 git commit。
- 待人工 UI 验收：播放页倍速行空白区域按住左拖时页面/封面随手指实时跟手移动，松手后才按 Swiper 原生规则切到歌词页或回弹（不再等抬手才开始动画）；歌词页倍速行空白区域上下拖动歌词列表跟手滚动，左右拖动页面跟手切回播放页；播放页倍速行向下拖复用底层 PlayerPage 手势达到阈值后关闭；倍速行视觉位置/高度/padding、DockBody 位置、歌词按钮随 morph 滑入滑出与 dockReveal 收起动画无偏移；点击倍速按钮/歌词按钮、拖动胶囊滑条及按压动效正常；从按钮图标上起手拖动尽量跟手；紧凑/分栏/歌词自动跟随/封面切歌/迷你播放器无回归。

## 修复：倍速入口行切页失效 + 歌词页倍速行空白区纵向滚动被阻断（2026-12-20，已完成自动验证，待人工 UI 验收）

- 现象：① 播放页倍速入口行整行区域左右滑动不响应切页；② 歌词页倍速入口行（速度按钮旁空白区域）上下滑动仍不能滚动歌词列表。
- 根因：① 倍速行手势改为私有 helper 动态返回 `GestureType`（`horizontalPageSwipeGesture()/speedRowGesture()`），播放页 `GestureGroup(Exclusive)` 多 Pan 竞争/动态返回手势不生效；② 歌词页虽然 Row 已设 `Transparent` 且只保留水平 PanGesture，但上层 PlayerDock 非 embedded 根 Column（Default）与 Index 包装 `PlayerDock` 的 `.hitTestBehavior(Default)` 仍命中并阻塞兄弟节点 LyricsPage 的 `List`，竖直触摸到不了歌词列表。
- 修复：
  - `components/PlayerDock.ets`：删除 `horizontalPageSwipeGesture()`/`speedRowGesture()` 及不再使用的 `PLAYER_DISMISS_SWIPE_START_DISTANCE_VP` 导入；新增 `@Builder SpeedEntryRowContent()`（`PlaybackSpeedDial` + `Blank()` + 有当前曲时的歌词 `TapButton`，图标/颜色/无障碍/按压反馈与滑动位移逻辑不变）；非 embedded、非 compact 行按 `canCollapsePlayer` 分支：播放页单个 `PanGesture(PanDirection.All, 16vp)`，`onActionEnd` 按主轴判定——`|offsetX| >= |offsetY|` 调 `resolvePageSwipeStep` 触发 `onPageSwipe`，否则 `offsetY > 0 && resolvePlayerDismissSwipe` 触发 `onSwipeDown`；歌词页 Row 保持 `HitTestMode.Transparent` + 仅水平 `PanGesture`。非 embedded 根 Column 新增 `.hitTestBehavior(canCollapsePlayer ? Default : Transparent)`；embedded 分支与布局尺寸/padding/视觉样式不变。
  - `pages/Index.ets`：非分栏 `PlayerDock` 包装层 `.hitTestBehavior` 由 `dockReveal > 0.9 ? Default : None` 改为 `dockReveal > 0.9 ? (pageIndex === 1 ? Default : Transparent) : None`，歌词页（pageIndex=2）将倍速行空白区域的竖直手势透传给歌词列表。
- 验证：`devecocli check arkts PlayerDock.ets Index.ets` 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-dock-gesture-fix.log`）exit 0（check arkts 480 files 0 errors；lint Issues 20 / Errors 0 / Warnings 18 / Suggestions 2 / Files checked 10；CompileArkTS 重新编译完成；build SUCCESSFUL；encoding 601 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 exit 0（`.ai/evidence/unit-dock-gesture-fix.log`，`test_result.txt` Tests run 669 / Failure 0 / Error 0 / Pass 669 / Ignore 0）。尚未 git commit。
- 待人工 UI 验收：播放页倍速入口行（倍速图标/空白区/歌词按钮处）左滑切到歌词页、下滑收起播放页，右滑为边界无操作；歌词页倍速入口行空白区域上下滑动歌词列表跟手滚动/惯性回弹并正常暂停恢复自动跟随，左右滑动仍可切回播放页；点击倍速图标仍展开胶囊/拖滑条生效、点击歌词按钮仍打开菜单且滑动不误触；紧凑模式、分栏 embedded 与转场中无回归。

## 修复：歌词页顶部歌名/歌手名文字区域左右滑动切歌无响应（2026-12-20，已完成自动验证，待人工 UI 验收）

- 现象/根因：歌词页顶部小封面左右滑动切歌正常，但歌名/歌手名文字区域滑动无响应。文字区 `Stack` 位于 `PlayerStageView` 的 `Swiper` 页内，Swiper 内置横向手势优先于子树中的 `PanGesture`，拖动被 Swiper 抢占，跟手/切歌逻辑收不到手势。
- 修复（仅 `entry/src/main/ets/pages/LyricsPage.ets`）：在承载歌名/歌手名的 `Stack` 上 `.clip(true)` 后新增 `.hitTestBehavior(HitTestMode.Block)`（SDK 注明自身响应命中并阻塞子节点、兄弟节点、祖先节点命中），阻断祖先 Swiper 参与横向手势；因 Block 会阻塞子节点命中，原位于歌名/歌手 `Text` 的 `onClick(onOpenSongMeta)`、无障碍按钮描述/角色及原 Column 的 `onTouch(infoDown/infoUp)` 统一迁到 Stack 自身（`.onAreaChange` 之后、`.gesture(GestureGroup(Exclusive, 左右 PanGesture))` 之前），Stack 设 `.accessibilityDescription(I18n.t('open_song_meta_a11y'))`/`.accessibilityRole(BUTTON)`/`.accessibilityLevel('yes')`/`.accessibilityGroup(true)`；两个主 `Text` 改为 `.accessibilityLevel('no')`；预览层 `HeaderSwipeInfo` 及包裹 Column 保持不可交互 `.accessibilityLevel('no')`；收藏 `TapButton`（Stack 兄弟节点、区域之外）与小封面共享层不受影响。`onAreaChange` 宽度测量/夹紧、跟手位移、marqueeOptions 暂停条件、阈值/动画/状态机均未改动。
- 验证：`devecocli check arkts entry/src/main/ets/pages/LyricsPage.ets` 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-lyrics-header-text-swipe.log`）exit 0（check arkts 480 files 0 errors；lint Issues 20 / Errors 0 / Warnings 18 / Suggestions 2 / Files checked 10；CompileArkTS 重新编译完成；build SUCCESSFUL；encoding 601 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 exit 0（`.ai/evidence/unit-lyrics-header-text-swipe.log`，`test_result.txt` Tests run 669 / Failure 0 / Error 0 / Pass 669）。尚未 git commit。
- 待人工 UI 验收：歌词页在歌名/歌手名文字区域左右拖动，文字跟手位移并在达到阈值（文本宽度 39% 与 24vp 取大）后切歌、未达阈值回弹；左滑下一首、右滑上一首，跑马灯在拖动/动画期间暂停、结束后恢复；轻点文字区域仍打开歌曲信息面板，滑动不误触发点击；收藏爱心按钮仍可点击且不触发文字滑动；小封面左右滑动切歌、顶部渐隐、歌词滚动/自动跟随、倍速行/歌词按钮无回归；切歌动画中/连续快速滑动无残留偏移。

## 修复：歌词页倍速入口行旁区域无法上下滚动歌词（2026-12-20，已完成自动验证，待人工 UI 验收）

- 现象/根因：歌词页倍速入口 Row 始终绑定包含 Down PanGesture 的 `GestureGroup(Exclusive, 水平, 向下)`，虽回调里有 `canCollapsePlayer` 守卫但竖直手势识别器仍存在并消费触摸，下层 `LyricsPage` 的 `List` 收不到滚动事件，导致速度按钮旁空白区域上下滑歌词不滚动。
- 修复（仅 `components/PlayerDock.ets`）：新增 `horizontalPageSwipeGesture(): GestureType` 与 `speedRowGesture(): GestureType`；`speedRowGesture()` 在 `!canCollapsePlayer`（歌词页）仅返回水平切页 PanGesture，不含 Down PanGesture；`canCollapsePlayer`（播放页）返回原水平+向下 `GestureGroup(Exclusive)`。倍速入口 Row 改为 `.gesture(this.speedRowGesture())` 与 `.hitTestBehavior(this.canCollapsePlayer ? HitTestMode.Default : HitTestMode.Transparent)`：播放页保持默认命中（不下传 Swiper/PlayerPage 双重触发）；歌词页 Transparent 只保留水平手势，竖直触摸透传下层歌词 List 正常跟手滚动，水平滑动仍可切回播放页。embedded/compact 分支与布局样式不变。
- 验证：`devecocli check arkts PlayerDock.ets` 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-lyrics-row-scroll.log`）exit 0（check arkts 480 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 601 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 exit 0（`.ai/evidence/unit-lyrics-row-scroll.log`，`test_result.txt` Tests run 669 / Failure 0 / Error 0 / Pass 669）。尚未 git commit。
- 待人工 UI 验收：歌词页在倍速按钮右侧空白区域/整行上下滑动（慢拖与快甩）歌词列表跟随手指滚动、有惯性/回弹并正常暂停与恢复自动跟随回中；歌词页该行水平滑动仍切回播放页且无双动画/错位；播放页该行左滑切歌词页、下滑关闭播放页及点击倍速/歌词按钮/胶囊滑条均无回归；空白区域轻点不产生非预期歌词跳转；紧凑/分栏模式与转场中无异常。

## 功能：封面区域与倍速入口行下滑关闭播放页（2026-12-20，已完成自动验证，待人工 UI 验收）

- 需求：播放页封面区域与倍速入口行区域响应向下滑动关闭播放页，与播放页其余区域一致；保留封面左右切歌、倍速行左右切页等既有手势。
- 实现：
  - 新增 `common/PlayerDismissRules.ets`：`PLAYER_DISMISS_SWIPE_START_DISTANCE_VP = 24`、`PLAYER_DISMISS_SWIPE_CLOSE_DISTANCE_VP = 64`、`PLAYER_DISMISS_SWIPE_CLOSE_VELOCITY_VP_S = 1000` 与 `resolvePlayerDismissSwipe(offsetY, velocityY)`（原 `PlayerPage` 判定抽为共用纯函数，非有限值按 0 处理）；新增 `test/PlayerDismissRules.test.ets` 2 条用例并注册 `List.test.ets`。
  - `PlayerPage.ets`：删除本地 `SWIPE_DOWN_*` 常量，改用共用启动距离与 `resolvePlayerDismissSwipe()`，其余区域行为不变。
  - `RootOverlayView.ets`：新增 `@Event onCoverSwipeDown`；封面根 Stack `.gesture` 改为 `GestureGroup(GestureMode.Exclusive, 水平跟手切歌 PanGesture, Down PanGesture(24vp))`，下滑 `onActionStart` 重置未完成水平跟手状态，`onActionEnd` 仅在 `coverSwipeEnabled()` 且 `resolvePlayerDismissSwipe` 时触发回调；`CoverMorphOverlay.ets` 透传 `onCoverSwipeDown`，`Index.ets` 传入 `collapsePlayerFromSwipe()`。
  - `PlayerDock.ets`：新增 `@Param canCollapsePlayer` 与 `@Event onSwipeDown`；非 `embedded`、非 `compact` 倍速入口 Row 的手势改为 `GestureGroup(GestureMode.Exclusive, 水平切页 PanGesture, Down PanGesture(24vp))`，仅 `canCollapsePlayer && resolvePlayerDismissSwipe` 时触发 `onSwipeDown`；`Index.ets` 传入 `canCollapsePlayer: this.pageIndex === 1` 与 `onSwipeDown: collapsePlayerFromSwipe()`。
- 验证：`devecocli check arkts` 8 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-dismiss-swipe-cover-speed.log`）exit 0（check arkts 480 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 601 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 exit 0（`.ai/evidence/unit-dismiss-swipe-cover-speed.log`，`test_result.txt` Tests run 669 / Failure 0 / Error 0 / Pass 669，含新增 2 条 `player_dismiss_rules`）。尚未 git commit。
- 待人工 UI 验收：播放页在封面区域下滑超过 64vp 或快速下甩（≥1000vp/s）收起播放页且动画与页面其余区域一致，短距离低速不收起；封面左右跟手切歌/点击进歌词/长按拖给小艺不受影响，歌词页封面下滑不关闭；播放页在倍速入口行（倍速图标/空白区/歌词按钮处）下滑同样收起播放页；倍速行左右滑仍切到歌词页，歌词页倍速行下滑不关闭；点击倍速/歌词按钮仍打开胶囊/菜单不误关闭；紧凑模式/分栏 embedded 无回归；关闭动画/打开返回转场中连续手势不叠加不错乱。

## 功能：倍速入口行左右滑动切换播放页/歌词页（2026-12-20，已完成自动验证，待人工 UI 验收）

- 需求：播放页/歌词页底部倍速调整入口行（倍速按钮到歌词按钮整行区域）响应左右滑动，左滑播放页→歌词页、右滑歌词页→播放页。
- 实现：
  - 新增 `common/PageSwipeRules.ets`：`PAGE_SWIPE_START_DISTANCE_VP = 16`、`PAGE_SWIPE_COMMIT_DISTANCE_VP = 48`、`PAGE_SWIPE_COMMIT_VELOCITY_VP_S = 800` 与纯函数 `resolvePageSwipeStep(offsetX, velocityX)`（左滑返回 +1 下一页、右滑返回 -1 上一页；未达距离/速度阈值、无效值或速度与位移方向相反返回 0）。新增 `test/PageSwipeRules.test.ets` 3 条用例并注册 `List.test.ets`。
  - `PlayerDock.ets`：新增 `@Event onPageSwipe: (step: number) => void`；仅在非 `embedded` 且 `!compact` 的倍速入口 `Row` 绑定水平 `PanGesture`（16vp 识别距离），`onActionEnd` 用 `resolvePageSwipeStep(event.offsetX, event.velocityX)` 判定并触发回调；不做行内容位移/状态变化，嵌入式分栏行与紧凑隐藏行不绑定。
  - `Index.ets`：新增 `switchPageFromDock(step)`：非分栏时 `step > 0 && pageIndex === 1` 调 `pageNav.toPage(2)`，`step < 0 && pageIndex === 2` 调 `pageNav.toPage(1)` 并复用现有封面 morph/Swiper/转场保护；向非分栏 `PlayerDock` 传入 `onPageSwipe` 回调。
- 验证：`devecocli check arkts` 5 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-dock-page-swipe.log`）exit 0（check arkts 479 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 599 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 exit 0（`.ai/evidence/unit-dock-page-swipe.log`，`test_result.txt` Tests run 667 / Failure 0 / Error 0 / Pass 667，含新增 3 条 `page_swipe_rules`）。尚未 git commit。
- 待人工 UI 验收：竖屏播放页在倍速入口行（倍速图标/空白区/歌词按钮处）左滑切到歌词页，歌词页该行右滑回播放页，页面与封面 morph、底部按钮位移同步；播放页右滑与歌词页左滑不切页；短距离低速不切页，超过 48vp 或高速轻扫且方向一致才切页，反向甩动不误切；点击倍速图标仍展开胶囊、拖动滑条生效、点击歌词按钮仍打开菜单且滑动不误触；紧凑模式行隐藏、分栏模式不触发切页；切页转场中连续滑动不叠加/不错乱，封面跟手切歌/下滑收起/Swiper 原有区域滑动无回归。

## 优化：封面跟手切歌邻曲封面预加载（2026-12-20，已完成自动验证，待人工 UI 验收）

- 需求：播放页与曲库页迷你播放器封面跟手滑动切歌时，邻曲封面原本未缓存会先短暂显示默认封面再异步加载替换；增加预加载，使拖动开始即直接显示邻曲封面。
- 实现：
  - 新增 `common/CoverPreload.ets`：`preloadCoverForDisplay(path, decodeSizePx)` 同步检查 `getCachedCoverHit`，未命中则调用 `getCoverAccess().loadCover(path, decodeSizePx)`（现有着色后台优先级/请求去重/LRU 缓存）预热，异常仅 `Logger.warn('Cover', ...)`；`preloadCoverForVp(path, decodeSizeVp, uiContext)` 使用与 `CoverArt.targetSize()` 相同的 `quantizeCoverDecodeSize(Math.ceil(uiContext.vp2px(decodeSizeVp)))` 计算档位。
  - `RootOverlayView.ets`：新增 `coverPreloadDecodeVp()`（`coverDecodeDimension > 0 ? coverDecodeDimension : coverDimension`）与 `preloadCoverSwipeTargets()`（仅 `coverSwipeEnabled()` 时调用 `onCoverSwipeTarget(±1)` 预热前后邻曲）；触发点覆盖 `aboutToAppear`、`onCoverSwipeAvailabilityChanged`（`@Monitor` 参数新增 `coverDecodeDimension`）、`onCoverIdentityChanged`、`beginCoverSwipe`、`handleSwipeCommitConsumed` 及 `recoverUnconsumedSwipe` 完成回调。
  - `MiniPlayer.ets`：新增 `preloadAdjacentCovers()`（`nextSong()/previousSong()` 的 `coverPath` 按 `Theme.MINI_COVER` 解码档位预热）；触发点覆盖 `aboutToAppear`、`onCurrentSongChanged`、`beginCoverSwipe`、`handleCoverSwipeCommitConsumed`。不改变现有 `CoverArt` 异步兜底、滑动阈值/提交/回弹与文本滑动逻辑。
- 验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-cover-preload.log`）exit 0（check arkts 478 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 597 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 exit 0（`.ai/evidence/unit-cover-preload.log`，`test_result.txt` Tests run 664 / Failure 0 / Error 0 / Pass 664）。尚未 git commit。
- 待人工 UI 验收：进入播放页/曲库页稳定停留后滑动封面，邻曲封面直接出现、不再短暂闪默认封面；连续切歌/外部切歌/旋转或分栏尺寸变化后立即滑动同样无默认占位闪帧；无封面邻曲仍显示默认占位（预期）；迷你播放器 44vp 圆形封面、播放页大封面拖动跟手、阈值/回弹/提交、前后台/外部切歌无残留；快速进出/切歌无卡顿与异常内存增长。

## 功能：播放页与迷你播放器封面左右跟手滑动切歌（2026-12-20，已完成自动验证，待人工 UI 验收）

- 需求：播放页与曲库页迷你播放器封面支持左右滑动切歌，封面图片随手指移动；切歌阈值跟随迷你播放器规则，左滑下一首、右滑上一首。
- 实现：
  - 新增 `common/SwipeCommitRules.ets`（`SWIPE_COMMIT_RATIO = 0.39`、`SWIPE_MIN_THRESHOLD = 24`，`swipeCommitThreshold/clampSwipeOffset/swipeDirectionFor/resolveSwipeStep` 纯函数）与 `model/CoverSwipeTarget.ets`；`MiniPlayer` 文本滑动改用共享阈值函数，无文本宽度时保留 60vp 回退；新增 `SwipeCommitRules.test.ets` 3 条用例并注册 `List.test.ets`。
  - 播放页：`Index.ets` 新增 `coverSwipeTarget()`（`peekNextSong/peekPreviousSong`）与 `commitCoverSwipe()`（`coverSlideState.arm(±1)` 后 `next()/previousTrack()`）；`CoverMorphOverlay` 透传 `currentSongId` 与回调；`RootOverlayView` 封面根 Stack 增加水平 `PanGesture`、跟手偏移/方向/邻曲目标、180ms 提交/回弹、500ms 兜底恢复及外部切歌/前后台/转场清理，并集成点击封面进歌词与长按拖给小艺的互斥。
  - 共享封面：`CoverArt.ets` 新增 `swipeOffsetX/swipeDirection/swipePreviewPath/swipeCommitted/swipeTargetSongId/currentSongId/onSwipeCommitConsumed`，支持邻曲封面异步预载、跟手双层位移、提交后预览提升并跳过二次推拉（`tryConsumeCommittedSwipe`），`path/currentSongId/foregroundSyncSeq` 统一监听。
  - 修复播放页滑动封面误切到歌词页：`RootOverlayView.build()` 由全屏 `Transparent` 外层 Stack 改为以封面矩形为唯一根 Stack（宽高 `coverDimension`、`position(coverX,coverY)`、`zIndex(2)`），播放页稳定态以 `HitTestMode.Block` 拦截封面区域手势，不再下传 `PlayerStageView` 的 `Swiper`；封面外区域不占命中，仍可左右滑进歌词页。
  - 迷你播放器：`MiniPlayer.ets` 左侧 44vp 封面 Stack 增加独立水平 `PanGesture`（16vp 启动）与封面滑动状态机，复用 `CoverArt` 新 Props；阈值 `swipeCommitThreshold(44)=24vp`，提交/回弹 180ms、500ms 兜底；外层文本滑动回调增加封面活动互斥守卫，`currentSongId`/`vm.coverForegroundSyncSeq`/`aboutToDisappear` 清理封面滑动状态；文本区域原有滑动切歌保持不变。
- 验证：`devecocli check arkts` 0 errors；`scripts/gate.ps1`（播放页修复 `.ai/evidence/gate-cover-swipe-hit.log`，迷你播放器 `.ai/evidence/gate-mini-cover-swipe.log`）exit 0（check arkts 477 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 596 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 exit 0（`.ai/evidence/unit-cover-swipe.log`、`.ai/evidence/unit-mini-cover-swipe.log`，`test_result.txt` Tests run 664 / Failure 0 / Error 0 / Pass 664，含新增 3 条 `swipe_commit_rules`）。尚未 git commit。
- 待人工 UI 验收：播放页封面左右拖动手势跟手、左下一首/右上一首、24vp/39% 规则按封面宽度生效，封面区域滑动不再切换到歌词页、封面外左右滑仍进歌词页，点击封面进歌词、长按封面拖给小艺正常；迷你播放器 44vp 圆形封面左右拖动跟手、24vp 阈值切歌/回弹、邻曲预览与提交无缝落图、无二次推拉/残留；迷你播放器文本区域滑动仍按文本宽度阈值切歌，封面按钮/进度环/点击进播放页正常，外部切歌/前后台/离开页面无残留偏移。

## 优化：歌手与专辑面板更名并交换列表顺序（2026-12-20，已完成自动验证，待人工 UI 验收）

- 需求：播放页“专辑与歌手”面板改名为“歌手与专辑”，面板下方两行入口顺序同步改为歌手在上、专辑在下。
- 实现：`base/element/string.json` 与 `en_US/element/string.json` 将资源键 `album_artist_title` 重命名为 `artist_album_title`，中文值改为“歌手与专辑”、英文值改为“Artist & Album”；`SongMetaSheet.ets` 标题资源改用 `app.string.artist_album_title`，`MetaContent()` 先渲染歌手行（`person_wave_3` + `I18n.t('artist')` + `artistName` + `artistCount` + `onOpenArtist`）再渲染专辑行（`album_sws` + `I18n.t('album')` + `albumName` + `albumCount` + `onOpenAlbum`）；`SongMetaSheet.ets`、`SheetSession.ets`、`IndexSheetRouter.ets` 相关注释同步为“歌手与专辑”。面板尺寸、行样式、统计与回调逻辑不变。
- 验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-artist-album-order.log`）exit 0（check arkts 475 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 593 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-artist-album-order.log`，`test_result.txt` Tests run 661 / Failure 0 / Error 0 / Pass 661）。尚未 git commit。
- 待人工 UI 验收：播放页点击歌名/歌手打开面板，顶部标题为“歌手与专辑”；第一行为歌手（名称+歌曲数，点击进入歌手歌曲列表），第二行为专辑（名称+歌曲数，点击进入专辑歌曲列表）；切换英文标题为“Artist & Album”且 Artist 在 Album 之上；歌曲缺少歌手或专辑时对应行禁用样式与点击行为不变。

## 优化：倍速按钮模糊圆底与胶囊菜单上移（2026-12-20，已完成自动验证，待人工 UI 验收）

- 需求：倍速折叠按钮加入与旁边歌词按钮一致的模糊圆形背景；点击弹出的胶囊菜单不再覆盖速度图标，菜单内不再显示速度图标。
- 实现：
  - `Theme.ets` 新增 `CONTROL_BACKDROP_BLUR = 14` 共享视觉令牌；`TapButton.ets` 删除本地 `GLASS_BACKDROP_BLUR` 并改用该令牌，歌词等圆形按钮模糊值保持不变。
  - `PlaybackSpeedDial.ets` 折叠按钮改为 44vp `Stack` 热区 + 36vp（`Theme.CONTROL_VISUAL_SIZE`）圆形 `Button`，透明背景叠加 `backdropBlur(Theme.CONTROL_BACKDROP_BLUR)`，`responseRegion` 保持 44vp 热区，保留速度图标切换动效、禁用态、无障碍与 `bindPopup` 锚点。
  - 弹层删除 `POPUP_OVERLAP_Y` 与底部速度图标 Button；`bindPopup` 改为 `targetSpace: 8` 且无 `offset`，胶囊位于按钮上方留间距不遮挡图标；`SpeedPopup` 仅保留当前倍速文字与竖向 Slider，改为 `Column({ space: 8 })` + 上下 18vp 内边距的自适应高度，删除 `PILL_HEIGHT`/`PILL_ICON_BUTTON_SIZE`。
  - `PlayerDock.ets` 新增 `SPEED_ENTRY_VISUAL_INSET = 4`，`embedded` 与普通竖屏倍速入口行 `padding.left` 改为 `Theme.PAGE_PADDING - SPEED_ENTRY_VISUAL_INSET`，使 36vp 圆底左边缘仍对齐 16vp。
- 验证：`devecocli check arkts` 4 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-speed-dial-blur.log`）exit 0（check arkts 475 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 593 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-speed-dial-blur.log`，`test_result.txt` Tests run 661 / Failure 0 / Error 0 / Pass 661）。尚未 git commit。
- 待人工 UI 验收：播放页竖屏与横屏/分栏模式下倍速按钮呈 36vp 模糊圆形背景、与右侧歌词按钮视觉一致且左缘对齐内容边界；点击后胶囊位于按钮上方约 8vp 间距、不遮挡速度图标，胶囊内仅显示当前倍速与竖向滑条；滑条拖动、点击遮罩收起、再次打开与图标更新正常，紧凑模式无回归。

## 优化：后台切歌回前台立即显示最新封面（2026-12-19，已完成自动验证，待人工 UI 验收）

- 背景/现象：后台/锁屏切歌时 ArkUI 暂停消费 UI 通知、渲染与动画帧（同歌词页 `LyricsUiSignalController` 已知限制），`CoverArt` 的 `path` 变更与推拉 `20ms + 220ms + 20ms` 定时器/`animateTo` 只能在回前台后执行，表现为回前台才开始刷新/推拉封面；后台不可见窗口无法渲染属系统限制，但回前台首帧应直接显示当前封面。
- 实现：
  - `PlayerViewModel.ets`：新增 `@Trace coverForegroundSyncSeq`；`onBackground()` 记录 `backgroundCoverSongVersion/backgroundCoverPath/backgroundCoverVersion`；`onForeground()` 开头调用 `syncCoverAfterForeground()`（早于 `initialized` 早返回），比较后台期间 `backgroundSongVersion`、当前 `coverPath`、`coverVersion` 是否变化，变化则递增 `coverForegroundSyncSeq`，无后台记录（冷启动）跳过。
  - `CoverArt.ets`：新增 `@Param foregroundSyncSeq` 与 private `handleForegroundSyncSeq`（`aboutToAppear` 取当前值，避免历史 seq 误判）、`nextPath`（`slideToPath` 加载完成记录，`resetNextLayer` 清空；`onSlideModeChanged` 提升 pending 时校验路径）；原 `@Monitor('path') onPathChanged` 合并为 `@Monitor('path', 'foregroundSyncSeq')`，seq 变化时调用 `applyImmediateCoverSync()`：清定时器、`slideToken++`、`resetNextLayer()`，空路径立即默认占位；匹配 `nextPath` 的 pending 图直接提升；否则同步查 `getCachedCoverHit(targetPath,targetSize)` 直接设置底层（尺寸不足则置 `upgradePending` 调 `load()` 升级）；缓存未命中先设 `currentPath=targetPath` 再 `load()` 到底层，使后续 path 回调因 `targetPath===currentPath` 不再启动推拉。前台 seq 不变时仍走原推拉两段启动/方向/结算逻辑。
  - 透传 `foregroundSyncSeq`：`MiniPlayer.ets` 直接传 `this.vm.coverForegroundSyncSeq`；`Index.ets` 向 `CoverMorphOverlay` 传 `this.vm.coverForegroundSyncSeq`，`CoverMorphOverlay.ets`/`RootOverlayView.ets` 新增同名 `@Param` 并最终传给共享 `CoverArt`；其它 `CoverArt` 使用方默认 0 不受影响。
- 验证：`devecocli check arkts` 6 files 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-background-cover-sync.log`）exit 0（check arkts 475 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 593 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-background-cover-sync.log`，`test_result.txt` Success 661 / Failure 0 / Error 0）。尚未 git commit。
- 待人工 UI 验收：播放页歌曲 A 后台/锁屏用播控切到 B 后回 App，播放页大封面与歌词页小封面首帧直接显示 B（无 A 旧封面停留、不回前台才启动推拉），标题/歌手同步 B；曲库页后台切歌回 App 迷你播放器封面首帧直接为 B，多次后台切歌返回只显示最终封面；默认封面↔有封面/后台封面异步补全切换正确无空白黑块；后台无切歌回前台封面不闪不额外刷新，前台正常切歌推拉动画/方向/首次反向/快速切歌无回归；回前台时若原推拉进行中直接落到当前封面不卡半程；长按拖拽给小艺、歌词滚动、共享封面 morph/展开返回转场无回归。

## 功能：播放页封面长按拖拽给小艺读取（2026-12-19，已完成自动验证，待真机人工验收）

- 需求：播放页长按封面图片并拖动，拖给小艺（Celia）读取该图片；保持播放页短按封面进歌词页、下滑收起不动。
- 实现（仅 `entry/src/main/ets/pages/index/components/RootOverlayView.ets`，即播放页共享 `CoverArt` 的实际容器）：新增 `coverDragEnabled()` = `pageIndex === 1 && !morphActive && openProgress < 0 && returnProgress < 0`（仅播放页稳定态，英雄/滑动转场与歌词页禁用）；新增 `coverDragFilePath()` 优先真实 `coverPath`（`fileExists` 校验），无真实封面/文件缺失回退 `DefaultCoverService.defaultPngPath(context)` 的预生成默认封面 PNG；`coverDragPreview()` 取 `getCoverAccess().getCachedCoverHit(coverPath,0)?.pixelMap`，无则 `peekDefaultArtwork()`；`buildCoverDragData()` 用 `fileUri.getUriFromPath` 构造 `unifiedDataChannel.Image`（同时设 `imageUri`/`uri`），记录与 `UnifiedDataProperties` 均设 `uriAuthorizationPolicies=[UriPermission.READ]`、`properties.shareOptions=ShareOptions.CROSS_APP`；`startCoverDrag(event)` 调 `event.setData(data)`、`event.dragBehavior=DragBehavior.COPY` 并返回含 `pixelMap` 预览的 `DragItemInfo`（无预览则空 `DragItemInfo` 走系统快照），异常捕获 `Logger.warn('Player', ...)` 降级不崩溃；封面容器新增 `.draggable(this.coverDragEnabled())` 与 `.onDragStart((event: DragEvent): DragItemInfo => this.startCoverDrag(event))`，不额外绑 LongPress（由系统长按约 500ms + 移动 >10vp 触发），不改 `CoverArt` 内 `draggable(false)`、`onClick`、accessibility、`module.json5`/权限/资源。未触碰 PlaybackSpeedDial 等既有未提交文件。
- 验证：`devecocli check arkts` RootOverlayView.ets 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-cover-drag-celia.log`）exit 0（check arkts 475 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 593 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-cover-drag-celia.log`，`test_result.txt` Success 661 / Failure 0 / Error 0）。尚未 git commit。
- 待真机人工 UI 验收：播放页（有真实封面的歌）长按封面约 0.5s 后拖动出现封面预览并跟随手指，拖到小艺入口/侧边栏/球后松手，小艺能读取/识别封面图片且应用不崩溃；无真实封面/默认封面歌同样可拖且小艺可读取默认封面图；短按封面仍进歌词页、点击/下滑收起不被新增 drag 抢占/误触发；歌词页小封面、迷你播放器、播放页↔歌词页转场期间无拖拽预览/误触发，播放页与歌词页封面推拉切换及共享封面 morph 无回归。若真机小艺不能读取 `file://` URI，记录现象，下一步改用 `UnifiedRecord(OPENHARMONY_PIXEL_MAP, PixelMap)` 或复制到可授权共享目录 URI。

## 功能：播放页与歌词页封面切歌推拉切换动画（2026-12-19，已完成自动验证，待人工 UI 验收）

- 需求：播放页大封面在切歌时也加入与迷你播放器一致的推拉切换动画（下一首旧图左出、新图右入；上一首反向）；播放页实际大封面由根层共享 `CoverArt`（`CoverMorphOverlay`→`RootOverlayView`）绘制，`PlayerPage` 只保留透明占位布局与 `onCoverFrame` 上报。
- 实现：
  - 新增 `entry/src/main/ets/viewmodel/CoverSlideState.ets`（`@ObservedV2` 单例 `coverSlideState`）：`@Trace direction`（1 下一首/-1 上一首）、`arm(direction)` 显式登记方向并带 1000ms pending 过期、`syncCurrentSong(songId)`、`onSongChanged(newId, previousId, nextId)`（pending 优先，否则旧曲==新曲上一首→+1、旧曲==新曲下一首→-1，其余默认 +1）。
  - `MiniPlayer.ets` 删除本地 `coverSlideDirection/pendingSlideDirection/pendingDirectionTimer/lastCoverSongId` 与方向推断/定时器方法（`aboutToDisappear` 一并移除）；`requestNextTrack/requestPreviousTrack` 改为 `coverSlideState.arm(1/-1)` 后切歌，`CoverArt` 传 `slideDirection: coverSlideState.direction`；`@Monitor('currentSongId')` 仅保留 `resetSwipe`。`PlayControls.ets` 上一首/下一首 `onTap` 在 `vm.previous()/vm.next()` 前分别 `coverSlideState.arm(-1/1)`（`vm.previous()` 仅 seek 不切歌时 pending 1s 过期不触发动画）。
  - `Index.ets` 在 `aboutToAppear` `vm.init(host)` 后 `coverSlideState.syncCurrentSong(...)`；新增 `@Monitor('vm.backgroundSongVersion') onCoverSongChanged` 读取新旧曲前后邻居调用 `coverSlideState.onSongChanged`；新增 `playerCoverSlideEnabled()` = `pageIndex === 1 && !morphState.morphActive && openProgress < 0 && returnProgress < 0`（仅播放页稳定态启用，英雄展开/返回、滑动/点击 morph 与歌词页关闭）；`CoverMorphOverlay` 传 `slideOnPathChange`/`slideDirection: coverSlideState.direction`。`CoverMorphOverlay.ets`/`RootOverlayView.ets` 增加同名 `@Param` 透传给共享 `CoverArt`（共享外层 `Stack` 已有 `borderRadius(coverRadius).clip(true)` 固定圆角视口，`dimension` 为播放页封面尺寸）。
  - `CoverArt.ets` 新增 `@Monitor('slideOnPathChange') onSlideModeChanged`：模式关闭时清定时器、`slideToken++`、`resetNextLayer()`，若在途滑动（`sliding || slideProgress>0`）且 `currentPath !== path` 则优先把已加载的 `nextPixelMap/nextHasCover` 提升到底层（路径为空则清占位），否则清 `currentPath` 调 `load()` 立即补载当前封面；`applyCachedCover()`/`isSatisfiedFromCache()` 放开滑模式缓存复用，避免滑模式首帧占位闪烁（路径变化仍走 `slideToPath()` 推拉）。
- 验证：`devecocli check arkts` 7 files 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-player-cover-slide.log`）exit 0（check arkts 475 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 593 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-player-cover-slide.log`，`test_result.txt` Success 661 / Failure 0 / Error 0）。尚未 git commit。
- 补充：歌词页封面同样启用推拉（2026-12-19）：歌词页顶部 48vp 小封面实际也由根层共享 `CoverArt` 绘制（`LyricsPage` 仅占位，`CoverMorphOverlay` 在 `coverMorph=1` 给出 `LYRIC_HEADER_COVER_SIZE=48`/`R_THUMB`，外层 `RootOverlayView` 固定圆角视口）；`Index.ets` 将 `playerCoverSlideEnabled()` 重命名为 `coverSlideEnabled()`，条件改为 `(pageIndex === 1 || pageIndex === 2) && !morphState.morphActive && openProgress < 0 && returnProgress < 0`，播放页/歌词页稳定态均启用，英雄与滑动/点击 morph 转场期间仍关闭；方向/推拉机制/圆角裁剪完全复用 `coverSlideState` 与共享 `CoverArt`，其它文件未改动。验证：`devecocli check arkts` Index.ets 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-lyrics-cover-slide.log`）exit 0（check arkts 475 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 593 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-lyrics-cover-slide.log`，Success 661 / Failure 0 / Error 0）。尚未 git commit。
- 待人工 UI 验收：播放页点下一首/上一首（含队列切歌）时大封面旧图滑出、新图正确一侧推入约 220ms，圆角裁剪完整无方形封面/空白黑块闪帧；首次反向（先连续下一首 2 次后首次上一首）立即反向；缓存封面再切回同样有推拉、无封面↔有封面切换自然；连续快速切歌/动画中途反向/切歌最终封面正确无残留；播放页↔歌词页滑动/点击封面、迷你播放器展开/返回英雄转场仍正常，动画中途触发转场立即显示当前封面无半程图形/方形裁剪；补充歌词页验收：歌词页稳定态点上一首/下一首（含队列切歌）顶部 48vp 小封面同样推拉、方向与首次反向正确、缓存/无封面切换自然、快速切歌无残留，切歌中途进出播放页转场立即显示当前封面无半程图形/方形裁剪，外屏短屏隐藏歌词头部时不异常；迷你播放器切歌方向与推拉、其它列表/歌单/队列封面无回归。

## 修复：迷你播放器切歌封面推拉切换动画（2026-12-19，已完成自动验证，待人工 UI 验收）

- 需求：用户要求切歌时迷你播放器封面有过渡动画，随后将原未提交的淡入淡出改为方向感知的「推拉」切换：下一首旧封面向左推出、新封面从右侧推入（`slideDirection > 0`）；上一首反向（`< 0`）；外部切歌优先按新旧曲相邻关系判断方向，队列任意跳转/无法判断默认下一首方向。
- 根因（推拉前半成品淡入的问题）：`MiniPlayer` 原通过 `fadeOnPathChange` 启用淡入，但 `CoverArt` 旧实现在 `animateTo` 同帧才条件挂载 `NextCoverLayer`，首次淡入可能直接呈终态；淡入结束后保留 `nextOpacity=1`，缓存封面下次切歌在同一帧内 0→1 无中间帧（视作无动画）：`crossfadeToPath` 的 `targetPath === currentPath` 早返回在 token 递增之前，`A→B→A` 时旧定时器可错把 B 提升为底层。
- 实现（`entry/src/main/ets/components/CoverArt.ets`）：`fadeOnPathChange` 重命名为 `slideOnPathChange`，新增 `@Param slideDirection`；状态改为 `sliding`/`slideProgress`/`slideDir` 与 `slideToken`/`slideStartTimer`/`slideSettleTimer`/`slideCleanupTimer`；`slideOnPathChange` 模式常驻顶层 `NextCoverLayer` 作为动画目标，底层平移 `-dir * progress * D`、顶层平移 `dir * (1 - progress) * D`（`D = dimension`），顶层可见性 `sliding || nextHasCover || slideProgress > 0`，根 `Stack` 仅在推拉模式 `.clip(true)` 裁剪防溢出；`slideToPath()` 先清定时器、`++slideToken`、重置顶层，再判断 `targetPath === currentPath`；`startSlide(token)` 延迟一帧（20ms）读取方向并 `animateTo({duration: 220, curve: Theme.EASE}, slideProgress=1)`，结束后校验 token 提升 `nextPixelMap/nextHasCover` 到底层并更新 `currentPath`，再延迟 20ms 校验 token `resetNextLayer()`（`slideProgress=0` + 顶层隐藏，新图无缝落到静态底层）；空封面占位/默认封面按同一推拉；`aboutToDisappear()` 清定时器并递增 token。非推拉模式（所有其它 `CoverArt` 使用方默认 false）行为不变。
- 实现（`entry/src/main/ets/components/library/MiniPlayer.ets`）：新增 `@Local coverSlideDirection` 传给 `CoverArt` 的 `slideDirection`，`CoverArt` 改用 `slideOnPathChange: true`；新增 `requestNextTrack()`/`requestPreviousTrack()`（设置方向 `+1/-1`、`pendingSlideDirection` 及 1000ms 过期定时器后调用 `vm.next()/previousTrack()`）替换 `commitSwipe` 两分支、下一首按钮 `onTap` 与无障碍自定义动作中的原本调用；`aboutToAppear()` 记录 `lastCoverSongId`，`@Monitor('currentSongId')` 调用 `updateCoverSlideDirection()`：显式 pending 优先，否则 `peekPreviousSong().id === oldId` → `+1`、`peekNextSong().id === oldId` → `-1`、其余 → `+1`；`aboutToDisappear()` 清 pending 定时器。未改动 `PlaybackSpeedDial` 等既有未提交文件。
- 验证：`devecocli check arkts` CoverArt.ets + MiniPlayer.ets 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-mini-cover-slide.log`）exit 0（check arkts 474 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 592 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-mini-cover-slide.log`，`test_result.txt` Success 661 / Failure 0 / Error 0）。尚未 git commit。
- 补充修复①（首次改变切歌方向仍按旧方向进入）：根因是空闲态顶层 `NextCoverLayer` 已渲染 translate 为 `旧slideDir*D`，`startSlide` 的 20ms 回调内同时改 `slideDir` 与 `slideProgress=1`（同一帧 `animateTo`），属性动画从已渲染旧起始位 `旧dir*D` 插值到 0，导致首次反向时新封面仍从旧方向进入；`CoverArt.startSlide()` 拆为两段：20ms 后读取方向，若 `nextDir !== slideDir` 先设置 `slideDir=nextDir; slideProgress=0` 并再等 20ms（`slideStartTimer` 串行、`clearSlideTimers` 可清、token 校验）提交新方向起始帧，再由 `animateSlide(token)` 启动 `animateTo`（同方向直接启动）；`resetNextLayer()` 保留 `slideDir`。例如先连续下一首后首次上一首，新封面立即从左侧进入。
- 补充修复②（切歌过程中露出方形封面图片）：根因是迷你封面 44vp/圆角 22vp 为圆形，根 `Stack` 仅方形 `.clip(true)`，移动子层的 `borderRadius+clip` 在 `.translate` 平移期间未稳定裁出圆角；改为根 `Stack` 在推拉模式 `.borderRadius(this.slideOnPathChange ? this.radius : 0).clip(this.slideOnPathChange)` 作为固定圆形视口，`BaseCoverLayer`/`NextCoverLayer` 在推拉模式 `.borderRadius(0)`（非推拉模式仍保留原 `this.radius` 与 clip），方形内容层在圆形视口后平移，切换全过程不再露出方形四角。
- 补充修复验证：`devecocli check arkts` CoverArt.ets 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-mini-cover-slide-fix.log`）exit 0（check arkts 474 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；build SUCCESSFUL；encoding 592 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-mini-cover-slide-fix.log`，Success 661 / Failure 0 / Error 0）。尚未 git commit。
- 待人工 UI 验收：曲库页迷你播放器点下一首/向左滑文本切歌时旧封面左出、新封面右入，向右滑文本切上一首反向，约 220ms 顺滑且裁剪在圆角方形内不溢出到文本/按钮/进度环；自动续播、锁屏/播控上一首/下一首、队列任意跳转方向符合规则且最终封面正确；缓存封面再切回同样有推拉而不是瞬切，无封面↔有封面切换占位/默认封面也参与推拉，封面异步补全平滑替换；连续快速切歌（含推拉中途切歌、A→B→A、上/下一首交替）无旧图残留/空白黑块闪帧，最终封面与当前歌曲一致、方向跟随最后一次操作；首次显示迷你播放器、进入/退出播放页共享封面动画、其它列表/歌单/队列面板封面无回归。补充验收：先连续下一首 2 次后第一次上一首，新封面立即从左侧进入（不沿用旧方向），再切回下一首立即恢复左出右入；推拉全过程始终是圆形视口裁剪，不出现方形封面或四角，两层衔接处无空白/黑块闪帧。

## 修复：播放全部左侧播放按钮进入/退出置灰无切换动画（2026-12-19，待人工 UI 验收）

- 现象/根因：点击「来源」循环到 0 首来源时，`PlayAllHeader.playAllCount` 变为 0，「播放全部」标题由 `@Monitor('playAllCount') → animateTo` 平滑变灰，但左侧 `PlayCircle` 使用 `@Local dimProgress + @Monitor('dimmed') → animateTo` 驱动双层 opacity；V2 状态管理下 `@Monitor` 异步回调与 `animateTo` 同步刷新冲突（官方 FAQ「Monitor使用限制及常见问题介绍」），且同一 tick 内父组件多个 `animateTo` 竞争导致过渡被吞，按钮直接跳到灰色终态。`TapButton` 存在同构的 `@Monitor('disabled') → animateTo` 风险。
- 实现：`PlayCircle.ets` 删除 `@Local dimProgress`/`aboutToAppear`/`@Monitor('dimmed')`，改为两层内置 `Stack`（正常态 ACCENT 圆底+ON_ACCENT 图标 / 置灰态 WHITE_08 圆底+TEXT_3 图标）整层交叉淡入，直接由 `@Param dimmed` 驱动 `.opacity(this.dimmed ? 0 : 1)` / `.opacity(this.dimmed ? 1 : 0)` 并在其后紧跟 `.animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })`；`TapButton.ets` 删除 `@Local disabledProgress`/`aboutToAppear`/`@Monitor('disabled')`，根 `Stack` 改为 `.opacity(this.disabled ? DISABLED_ACTION_OPACITY : 1).animation(...)`，`dimColor` 非空时两层 `Icon` 改为 `this.disabled ? 0 : 1` / `1 : 0` + 同参数 `.animation(...)`；对外 `@Param`/`@Event`/按压/无障碍/点击守卫/`.enabled` 全部不变；`PlayAllHeader.ets` 未改动。
- 验证：`devecocli check arkts` 2 files 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-playcircle-dim.log`）exit 0（check arkts 471 files 0 errors；lint incremental Issues 1 / Errors 0 / Warnings 0 / Suggestions 1；build SUCCESSFUL；encoding 588 files 0 U+FFFD；invalidation 471 files 0 violation；schema 8 tables；silent catch 87/87；V1/V2 0 violation）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-playcircle-dim.log`，`test_result.txt` Success 654 / Failure 0 / Error 0）。
- 待人工 UI 验收：歌曲页点「来源」循环到 0 首来源再切回，播放圆按钮绿底白图标与「播放全部 0」标题同时约 200ms 平滑变灰（WHITE_08 圆底+TEXT_3 图标）/恢复，快速连点 0↔N 无跳变卡态；进入/退出管理态与空库时来源/排序/管理/全选按钮置灰↔恢复平滑（TapButton），管理↔全选互换与播放全部整组 0.4 透明度过渡正常；设置页/底部面板/播放页其它 TapButton 禁用按钮可用性变化过渡平滑、按压反馈与禁用点击拦截不变；播放页主播放/迷你播放器 PlayCircle 播放暂停图标切换与按压缩放正常、无双层残影。若真机上 TapButton 双层 Icon 仍瞬切（外层不可见容器动画问题），把每个 Icon 包一层普通 Stack（宽高 iconSize）并将 `.opacity/.animation` 放到该 Stack 上；若 PlayCircle 隐式动画仍不生效，回退方案为保留原 `@Monitor+animateTo` 结构并将赋值包进 `UIUtils.applySync`（API 22+）。尚未 git commit。

## 撤销：删除设置页主题设置并恢复固定深色（2026-12-19）

- 应用户要求完整回退“主题设置（自动/深色/浅色）”功能：`common/Theme.ets`（恢复静态令牌+`applyMode` 批量赋值）、`entryability/EntryAbility.ets`（恢复 `applyForcedDarkMode` 与强制 `COLOR_MODE_DARK`）、`pages/index/IndexWindowController.ets`（固定 `Theme.applyMode(true)` + 系统栏 dark）、`viewmodel/AppUiState.ets`、`pages/SettingsPage.ets`、`pages/settings/SettingsSections.ets`、组件默认色哨兵修正（Icons/TapButton/Background/EmptyStateView/RingProgress/CoverDownloadRing/SearchField/SheetHeader/SheetScaffold）、base/en_US 文案均 `git checkout HEAD` 回退；删除 `model/AppThemeMode.ets`、`common/ThemeState.ets`、`service/ThemeModeService.ets`、`test/AppThemeMode.test.ets`；`Index.ets` 仅移除主题相关 imports/`setThemeMode`/`Background.dark`/SettingsPage 主题参数（保留 `active: this.dockReveal > 0.9` 与 `onOpenSpeed` 移除）；`List.test.ets` 仅移除 `appThemeModeTest`（保留 `playbackSpeedTest`）；保留全部 PlaybackSpeedDial 未提交改动与已提交基线功能。
- 验证：主题关键字残留 0（仅剩基线既有的 `applyThemeMode()` 方法名）；`devecocli check arkts` 保留改动 6 files 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-remove-theme-setting.log`）exit 0（check arkts 474 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 592 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-remove-theme-setting.log`，Success 661 / Failure 0 / Error 0，即移除 3 条 AppThemeMode 用例后回归基线）。

## 样式：加大倍速滑动条手柄直径（2026-12-19，已完成自动验证，待人工 UI 验收）

- `PlaybackSpeedDial.ets`：官方竖向 `Slider` 的 `.blockSize({ width: 20, height: 20 })` → `{ width: 24, height: 24 }`（+4vp）；`PILL_SLIDER_WIDTH 40` 内左右各余 8vp、距 `PILL_WIDTH 52` 胶囊内壁 14vp，不贴边/不裁切；轨道粗细 6vp、`blockBorderWidth 2`、颜色预设、吸附七档、胶囊尺寸与全部交互不变。
- 验证：`devecocli check arkts` PlaybackSpeedDial.ets 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-speed-dial-thumb.log`）exit 0（check arkts 474 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 592 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-speed-dial-thumb.log`，Success 661 / Failure 0 / Error 0）。
- 待人工 UI 验收：暗/浅色下展开胶囊，手柄明显变大且完整显示在胶囊内不裁切，拖到最小/最大档位与被选轨道/刻度正常，0.5x–2.0x 七档吸附与实时生效不变；淡入淡出、无按压动效、收起、无障碍无回归。尚未 git commit。

## 修复：关闭倍速胶囊时速度图标瞬间位移跳变（2026-12-19，已完成自动验证，待人工 UI 验收）

- 根因：外部折叠图标始终显示在胶囊底部图标正下方（同位置/同尺寸/同色），但 `bindPopup` 未设 `transition`，关闭时胶囊（含底部图标）播放官方默认退出动效（含缩放/位移），静止折叠图标与移动中的胶囊图标叠加，关闭瞬间图标看似跳动。
- 修复：`PlaybackSpeedDial.ets` 新增 `POPUP_FADE_MS = Theme.D_DISABLED`（200ms），`bindPopup` 增加 `transition: TransitionEffect.OPACITY.animation({ duration: POPUP_FADE_MS, curve: Theme.EASE })`；胶囊开合仅原地淡入淡出、不再缩放/位移，胶囊图标原位淡出后无缝露出同位置、24vp、`Theme.TEXT_2` 的折叠图标。其余 `offset/POPUP_OVERLAP_Y=50`、颜色、`stateEffect:false`、遮罩、`onStateChange` 逻辑不变。
- 验证：`devecocli check arkts` PlaybackSpeedDial.ets 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-speed-dial-fade.log`）exit 0（check arkts 474 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 592 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-speed-dial-fade.log`，Success 661 / Failure 0 / Error 0）。
- 待人工 UI 验收：暗/浅色下点底部图标关闭、点外部遮罩关闭，胶囊仅原地淡出无缩放/位移，速度图标位置全程不跳动、与折叠图标重合，无闪烁/重影/亮度突变；打开同样纯淡入；七档吸附/无按压动效/收起/无障碍无回归。尚未 git commit。

## 样式：删除倍速图标按压/松开动效（2026-12-19，已完成自动验证，待人工 UI 验收）

- `PlaybackSpeedDial.ets`：折叠态倍速按钮 `Button({ type: ButtonType.Circle, stateEffect: this.active })` 与胶囊底部图标按钮 `Button({ type: ButtonType.Circle, stateEffect: true })` 均改为 `stateEffect: false`，彻底关闭官方 Button 的按压缩放/松开回弹动效；保留 `.enabled(this.active)`、`toggleExpanded()` 的 active 守卫、`onClick`、热区、无障碍、`bindPopup` 全部逻辑；`iconOpacity/iconScale` 的档位切换淡入（`playIconSwitch`，仅滑块/外部改速时触发）保留。
- 验证：`devecocli check arkts` PlaybackSpeedDial.ets 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-speed-dial-no-press.log`）exit 0（check arkts 474 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 592 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-speed-dial-no-press.log`，Success 661 / Failure 0 / Error 0）。
- 待人工 UI 验收：按住/松开折叠倍速图标与胶囊底部图标全程无缩放/变暗/回弹/涟漪等按压松开动效；点击仍可展开/收起、遮罩不穿透、禁用态不可展开；滑块档位切换淡入仍正常；收起无闪烁、无障碍无回归。尚未 git commit。

## 修复：收起倍速胶囊后外部按钮图标闪烁（2026-12-19，已完成自动验证，待人工 UI 验收）

- 根因：`PlaybackSpeedDial` 外部折叠按钮直接 `.opacity(this.expanded ? 0 : 1)`，而 `bindPopup` 的 `onStateChange(isVisible=false)` 随逻辑关闭立即触发（`CustomPopupOptions` 无 `onDidDisappear`，关闭默认退出动效仍在播放）；收起时外部图标先 0→1 出现、胶囊与其底部图标/不透明底仍在淡出，叠加重影+亮度跳变表现为闪烁。
- 修复：删除外部按钮 `.opacity(this.expanded ? 0 : 1)`（图标始终在原位；展开时被不透明 `Theme.CARD_SOLID` 胶囊完整覆盖，收起动画淡出自然露出原图标）；胶囊底部图标颜色 `Theme.TEXT_1` → `Theme.TEXT_2` 与折叠图标一致；展开态外部按钮 `.accessibilityLevel(this.expanded ? 'no' : 'auto')` 避免读屏重复。其余 `bindPopup` 参数/胶囊尺寸/滑条/吸附/无障碍逻辑不变。
- 验证：`devecocli check arkts` PlaybackSpeedDial.ets 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-speed-dial-flicker.log`）exit 0（check arkts 474 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 592 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-speed-dial-flicker.log`，Success 661 / Failure 0 / Error 0）。
- 待人工 UI 验收：暗/浅色下点底部图标收起与点外部遮罩收起，折叠图标全程稳定在原位无闪烁/重影/亮度跳变；展开无图标瞬隐；胶囊图标与折叠图标位置/大小/颜色一致；连续开合不错乱、遮罩不穿透、读屏展开态只读胶囊内容；七档吸附/收起/无障碍无回归。尚未 git commit。

## 样式：倍速胶囊底部图标与折叠按钮图标位置重合（2026-12-19，已完成自动验证，待人工 UI 验收）

- `PlaybackSpeedDial.ets`：`POPUP_OVERLAP_Y` 由 `DIAL_BUTTON_SIZE`（44）改为按图标中心对齐推导的 `DIAL_BUTTON_SIZE / 2 + PILL_BOTTOM_PADDING + PILL_ICON_BUTTON_SIZE / 2`（= 50vp），使 `Placement.Top + offset.y` 后胶囊底边位于按钮顶边下方 50vp、胶囊内 24vp 图标中心 = `50 - (8 + 20) = 22vp` 与 44vp 折叠按钮图标中心重合；水平方向 `Placement.Top` 居中 + 胶囊内 40vp 图标按钮与图标居中，天然重合；同步更新类注释（无背景折叠按钮 / 胶囊图标重合）。
- 验证：`devecocli check arkts` PlaybackSpeedDial.ets 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-speed-dial-icon-align.log`）exit 0（check arkts 474 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 592 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-speed-dial-icon-align.log`，Success 661 / Failure 0 / Error 0）。
- 待人工 UI 验收：展开/收起瞬间胶囊底部倍速图标与原折叠按钮图标位置不跳动（中心重合、大小均 24vp）；胶囊顶边较此前下移 6vp、仍向上展开且顶部倍速文字不贴顶；点底部图标/外部遮罩可收起；七档吸附/实时生效/无障碍无回归。尚未 git commit。

## 样式：倍速胶囊收窄到 52vp + 改用 Theme 预设颜色（2026-12-19，已完成自动验证，待人工 UI 验收）

- `PlaybackSpeedDial.ets`：`PILL_WIDTH` 64 → 52（`PILL_RADIUS = PILL_WIDTH / 2` 自动 32 → 26），`PILL_SLIDER_WIDTH` 48 → 40（对齐竖向 Slider 默认宽，`blockSize 20` 左右各余 10vp，胶囊左右各留 6vp）；`PILL_HEIGHT 264 / PILL_SLIDER_HEIGHT 150 / PILL_TOP_PADDING 24 / PILL_BOTTOM_PADDING 8 / PILL_ICON_BUTTON_SIZE 40 / PILL_ICON_SIZE 24` 与折叠按钮 44 热区、`POPUP_OVERLAP_Y`、全部交互逻辑不变。
- 颜色改为复用 Theme 预设（删除自建的 `SPEED_DIAL_PILL_BG/PILL_FG/TRACK/ACTIVE`，`Theme.ets` 回到基线）：胶囊底与 `popupColor`/`blockBorderColor` 用 `Theme.CARD_SOLID`（暗 `#222222` / 浅 `#FFFFFF`，与播放页菜单弹层一致）；顶部倍速文字与底部图标用 `Theme.TEXT_1`；竖向滑轨用 `Theme.TRACK_UNPLAYED`；已选轨道/滑块用 `Theme.ACCENT`；折叠按钮保持透明底 + `Theme.TEXT_2` 图标。`grep SPEED_DIAL` 残留 0。
- 验证：`devecocli check arkts` PlaybackSpeedDial.ets 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-speed-dial-width.log`）exit 0（check arkts 474 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 592 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-speed-dial-width.log`，`test_result.txt` Success 661 / Failure 0 / Error 0）。
- 待人工 UI 验收：暗/浅色下展开胶囊 52×264、圆角 26、竖向滑块 40vp 居中不裁切；顶部 `1.0x`/`1.25x` 与底部图标完整居中（大字体若挤压可加 `maxLines(1)+Ellipsis` 或宽度微调 56）；顶部文字仍下移 24vp 不贴顶；胶囊底色/文字/滑轨/滑块与播放页菜单/进度条预设配色一致；折叠按钮透明底无背景；七档吸附/收起/无障碍无回归。尚未 git commit。

## 样式：倍速胶囊暗色适配 + 折叠按钮去背景 + 顶部文字下移（2026-12-19，已完成自动验证，待人工 UI 验收）

- `Theme.ets`：删除 `SPEED_DIAL_BG/SPEED_DIAL_FG`；暗色胶囊 `SPEED_DIAL_PILL_BG = rgba(52,60,76,0.94)`、`SPEED_DIAL_PILL_FG = rgba(255,255,255,0.92)`、`SPEED_DIAL_TRACK = rgba(255,255,255,0.22)`；新增 `SPEED_DIAL_ACTIVE`（暗 `#3E9B63` / 浅 `#256A3C`）；浅色胶囊（白底 `#1F2937` 字 / 轨道 `rgba(15,23,42,0.16)`）保持不变。
- `PlaybackSpeedDial.ets`：折叠圆形按钮 `.backgroundColor(Color.Transparent)` + 图标 `Theme.TEXT_2`（无圆底背景，保留 44vp 热区与 `stateEffect`）；`PILL_TOP_PADDING` 14 → 24（顶部倍速提示文字下移 10vp）；竖向 Slider `selectedColor/blockColor` 改用 `Theme.SPEED_DIAL_ACTIVE`，`blockBorderColor` 仍为 `SPEED_DIAL_PILL_BG`。
- 验证：`devecocli check arkts` 2 files 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-speed-dial-dark.log`）exit 0（check arkts 474 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 592 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-speed-dial-dark.log`，Success 661 / Failure 0 / Error 0）。
- 待人工 UI 验收：暗色主题下展开胶囊为深色半透明底、浅色数值与底部图标、浅色轨道+较亮绿色滑块；顶部 `1.0x` 下移不贴圆角、内容无裁切；折叠态只有倍速图标无背景；浅色主题胶囊仍白色胶囊+深字+原绿色滑块；七档吸附/收起/无障碍无回归。尚未 git commit。

## 功能：倍速竖向滑动条展开交互（2026-12-19，已完成自动验证，待人工 UI 验收）

- 需求：仿 off.jpg → on.jpg，点击播放页/歌词页左下倍速圆按钮后原位向上展开浅色竖向胶囊滑动条控制播放速度；取代原点击弹出底部 `PlaybackSpeedSheet` 的入口交互（原 Sheet/`SheetKind.SPEED` 分支保留为不可达休眠路径，未改 `SheetSession.test.ets`）。
- 实现：`Theme.ets` 新增 5 个 `SPEED_DIAL_*` 令牌（`BG/FG/PILL_BG/PILL_FG/TRACK`，暗/浅色双赋值）；新增 `components/PlaybackSpeedDial.ets`（`@ComponentV2`）：折叠态 44vp 官方 `Button(Circle)` + `speed-*` 图标 + `bindPopup(Placement.Top, enableArrow:false, autoCancel, mask, popupColor=PILL_BG, radius=32, shadow=OUTER_DEFAULT_MD, targetSpace:0, offset y=44)`，展开时按钮 opacity 0 保留锚点；`@Builder SpeedPopup` 为 64×264 胶囊：顶部当前倍速文案、中部 `Slider({ direction: Axis.Vertical, reverse: true, style: SliderStyle.InSet, step: 0.25, showSteps: true })` 48×150（`onChange` 吸附 `snapPlaybackSpeed`，Begin 不提交，档位变化实时 `onSpeedChange`）、底部 40vp 图标按钮点击收起；`@Monitor('playbackSpeed')` 同步并对档位切换播放 160ms 图标淡入，`@Monitor('active')` 为 false 时收起；无障碍复用 `playback_speed_a11y`/`playback_speed_slider`。
- 接入：`PlayerDock.ets` 两处（普通竖屏/embedded 分栏）替换为 `PlaybackSpeedDial` 并直连 `vm.setPlaybackSpeed(speed)`；新增 `@Param active`（非 embedded 由宿主传入），删除 `onOpenSpeed` 事件/透传及 `Index.ets` 两处 `onOpenSpeed`（非分栏 `PlayerDock` 传 `active: this.dockReveal > 0.9`）；`PlayerStageView.ets` 移除 `onOpenSpeed`；删除无引用的 `components/PlaybackSpeedButton.ets`。
- 测试：新增 `entry/src/test/PlaybackSpeed.test.ets`（3 条：吸附七档与边界、七档文案与兜底、档位与 MIN/MAX/STEP 常量一致性）并注册 `List.test.ets`。
- 验证：`devecocli check arkts` 7 files 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-speed-dial.log`）exit 0（check arkts 474 files 0 errors；lint incremental Issues 18 / Errors 0 / Warnings 17 / Suggestions 1，且改动文件 0 告警；build SUCCESSFUL；encoding 592 files 0 U+FFFD；invalidation 474 0 violation；schema 8 tables；silent catch 89/89；V1/V2 0 violation）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-speed-dial.log`，`test_result.txt` Success 661 / Failure 0 / Error 0）。
- 待人工 UI 验收：播放页与歌词页点击左下倍速圆按钮，原位向上展开浅色竖胶囊（顶部数值、中部竖滑条、底部倍速图标）且不挤压控件；拖动/点击滑块在 0.5x–2.0x 七档吸附（上=2.0x 下=0.5x）实时生效并持久化，图标/数值同步；点底部图标或外部遮罩收起；切到列表/收起播放器/打开 Sheet 自动收起；竖屏、平板分栏 embedded、深/浅色主题正常，紧凑外屏保持原隐藏，无障碍朗读正常。若真机上 popup 默认容器/位置有偏差，按计划调整 `offset/targetSpace` 或改根级 `Stack` 遮罩+底部锚定胶囊覆盖层。尚未 git commit。

## 版本号更新：1.5.1 → 1.5.2（2026-12-19）

- `AppScope/app.json5`：`versionName` 1.5.1 → 1.5.2；`versionCode` 1000022 → 1000023；`buildVersion` 保持 "1"，其余字段未动。
- 自动验证：`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-version-1.5.2.log`）exit 0（check arkts 474 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；构建产物 `entry/build/default/intermediates/{merge_profile,process_profile,res,package}/default/module.json` 已确认 `"versionCode": 1000023, "versionName": "1.5.2"`；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-version-1.5.2.log`，`test_result.txt` Success 658 / Failure 0 / Error 0）。
- 待人工验收（可选）：真机覆盖安装后系统应用信息/关于页显示版本 1.5.2，覆盖安装成功。尚未 git commit。

## 文案：云端音频空态（2026-12-19）

- `entry/src/main/resources/base/element/string.json` 与 `en_US/element/string.json` 的 `cloud_audio_empty` 由「没有可管理的歌曲」改为「没有云端音频」（英文 "No cloud audio"）。
- 验证：`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-cloud-audio-empty.log`）exit 0（check arkts 474 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 591 files 0 U+FFFD；其余静态门禁通过）。尚未 git commit。

## 优化：音乐文件夹导入卡顿（2026-12-19，已完成自动验证，待人工 UI/性能验收）

- 根因：① `MusicFolderSyncController.recordImportedSong` 逐首 `publishImportedSong`（`songs.concat` + `bumpLibraryVersion`）→ Index 的 `@Monitor('vm.libraryVersion')` 与 `@Monitor('vm.songs')` 各触发全库过滤/排序/分组 + LazyForEach 整表 reload，设置面板 `countSongsByFolderKey` 等也逐首重算（O(N² log N)）；② `commitFolderSongs` 在 UI 线程同步 `SongRepository.save`（`DELETE FROM songs` + `batchInsertSync` 全量行）；③ 每首 `LoudnessTagService.readTrackGain` 在主线程 `openSync/statSync` 并对头/尾最多 ~2MB 字节做多轮 `indexOf` 扫描；`AudioImportStore` 每首两次同步 stat；`CoverFileStore.saveCoverBuffer` 同步 `openSync/writeSync/renameSync`；④ `MusicFolderService.scan` 逐音频串行 stat。
- 实现：切片1 `MusicFolderSyncController.ets` 的 `recordImportedSong` 删除 `publishImportedSong`（保留 `setFolderSyncAddedCount` 实时计数），`partitionFolderSongs` 调 `FolderSyncRules.appendFolderAddedSongs`（纯函数，提交时追加新增并跳过重复 id），`discardFolderSyncAdditions` 改为只对未发布新增 `deleteSong` 清理（不再改曲库/索引/版本）；`commitFolderSongs` 改 async 并等待增量写库。切片2 新增 `SongRepository.saveFolderDeltaAsync(added, updated, removedIds)`（`store.createTransaction()` 异步事务：分批 `delete`、按 id `update` 保留 rowid、分批 `batchInsert` 新增，`commit/rollback`，成功 `notifySongsChanged`，失败返回 false 由 `commitFolderSongs` 回退 `saveSongs`），经 `SongLibraryStore`/`LibraryCacheAccess` 透传。切片3 新增 `common/LoudnessTagScan.ets`（纯函数：header/尾部上限常量、`LoudnessTagInfo`、`readCustomLoudnessTag`、`scanLoudnessTagBytes`、`parseLoudnessGainText/PeakText`、`encode/decodeLoudnessTagInfo`、`expandedHeadLength`）、`service/audio/TagScanCore.ets`（同步文件读+扫描）、`service/audio/LoudnessScanTask.ets`（`@Concurrent scanLoudnessTask/scanTrackNumberTask`）；`LoudnessTagService.readTrackGain/readTrackNumber` 改走 `taskpool.execute`，任务失败回退原主线程异步实现；`AudioImportStore.buildSongFromPath` 用 `await fileIo.stat/access`（`statPathAsync/pathExistsAsync`）并复用已打开源 fd stat，`CoverFileStore.saveCoverBuffer` 改 `await fileIo.open/write/close/rename` + `fileExistsAsync`。切片4 `MusicFolderService.scan` 逐音频 stat 改每批 8 个 `Promise.all` 有限并发（顺序不变）。未做计划中的可选项：新增计数 100ms 节流、封面索引延迟 flush、指纹任务批量化。
- 测试：`FolderSyncRules.test.ets` 新增 `appends_added_songs_after_existing_with_id_dedup`；`AudioLoudness.test.ets` 新增 3 条（`parses_loudness_text_values`、`reads_custom_info_loudness_with_peak`、`scans_replaygain_bytes_and_round_trips_encoding`）。
- 验证：`devecocli check arkts` 改动文件 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-folder-import-perf.log`）exit 0（check arkts 474 files 0 errors；lint incremental Issues 17 / Errors 0 / Warnings 16 / Suggestions 1；build SUCCESSFUL；encoding 591 files 0 U+FFFD；invalidation 474 files 0 violation；schema 8 tables；silent catch 89/89；V1/V2 0 violation）；全量单测 `hvigorw ... test` exit 0（`.ai/evidence/unit-folder-import-perf.log`，`test_result.txt` Success 658 / Failure 0 / Error 0）。此前待提交的 PlayCircle/TapButton 置灰动画改动已提交为 `0f9f7e2 fix: animate disabled state of play and icon buttons`。
- 待人工 UI/性能验收：设置 → 音乐文件夹 → 添加文件夹选 50+ 首文件夹，扫描/导入期间拖动设置面板与观察进度流畅无长冻结，新增计数平滑递增，结束后曲库一次性出现全部歌曲且排序/播放全部计数正确、Toast 统计正确；再次同步无新增时不重建且快速；改名/移动/同内容副本/修改文件/缺失文件/同名 lrc/空与部分扫描保护行为与改前一致；导入中取消/失败（返回或强制停止视路径）后无残留歌曲/孤儿沙箱文件（直连源文件不删），下次同步可正常导入；曲库重启后歌曲顺序与数据完整（`RDB saveFolderDelta` 日志记录 +/~/- 与耗时）。尚未 git commit 本次优化。

## 修复：NAS 在线切歌迷你播放器进度环先闪到 100%（已完成，用户确认可用）

- 根因：`MiniProgressRing` 原先把毫秒 `positionMs` 作为 `value`、`durationMs` 作为 `total`；NAS 在线切歌同步将 `durationMs` 置 0 时 `total` 从旧总时长跳变为 1，`Progress` 在 `enableSmoothEffect` 下旧毫秒 value 与新 total=1 错配被裁剪为 100%，表现为先满环再归零（上一轮 `invalidatePlayerCallbacks` 已阻止旧播放器 timeUpdate 回写，但无法消除该 value/total 错配）。
- 修复：新增 `common/ProgressRatio.ets` 纯函数 `progressRatio(value, total)`（非法/总时长 <=0 返回 0，结果裁剪 [0,1]）；`MiniProgressRing` 改为 `value: progressRatio(positionMs, durationMs)` 且 `total: 1`（与 `CoverDownloadRing` 归一化用法一致）；新增 `ProgressRatio.test.ets` 3 条并注册到 `List.test.ets`。
- 清理（同轮后续）：`RingProgress` 移除恒为 1 的 `total` 参数并固定传 `total: 1`（`CoverDownloadRing`、`MiniProgressRing` 调用同步移除）；`OnlinePlaybackController` 提取 `prepareOnlineSong` / `activateOnlineSong` 复用 `playNasOnline` / `playOnlineIndex` / `nextOnline` / `previousOnline` 的重复切歌状态重置（调用顺序不变）；更新 `MiniProgressRing` 过期「@ObjectLink」注释与 `startOnlineTarget` 旧根因注释。保留 `AudioService.invalidatePlayerCallbacks` 链路与 `PlayingBadge` `!visible` 守卫（仍必要）。
- 验证：`devecocli check arkts` 4 files 0 errors；touch 后 `devecocli build` BUILD SUCCESSFUL（exit 0，含 `Finished :entry:default@CompileArkTS`）；`check lint --incremental` Errors 0（18 warning / 2 suggestion 基线）；encoding(586)/invalidation(470)/schema/silent-catch(86)/V1-V2(470) 全过；全量单测 632/632（Failure 0 / Error 0，`progress_ratio` 3 条 Success）。
- 待人工验收：NAS 下载/上传封面进度环（`CoverDownloadRing`）与迷你播放器进度环在本地切歌、暂停/继续、拖动进度下显示与平滑过渡正常。

## 修复：播放中切歌老歌曲封面徽标先变播放再消失（已完成自动验证，待人工验收）

- 根因：`PlayingBadge.onPlayingChanged()` 在 `!visible` 分支直接 `showPause = playing`，切歌时老行 `visible` 与按 `isCurrent` 门控的 `playing` 同时变 false，图标先翻成播放再执行淡出；且 `SongListView`/`CategoryDetailView`/`LyricsApplySheet` 传 `isCurrent && vm.isPlaying`，与 `GroupSongsSheet`/`QueueSheet` 的全局播放态不一致。
- 修复：`PlayingBadge.onPlayingChanged()` 在 `!visible` 时直接 return（出现前由 `scheduleVisibilityAnimation(true)` 与 `aboutToAppear` 同步 `showPause`）；上述三处 `playing` 统一改为 `this.vm.isPlaying`。
- 验证：`devecocli check arkts` 4 files 0 errors；`devecocli build` BUILD SUCCESSFUL（exit 0）；`check lint --incremental` Errors 0（18 warning / 2 suggestion，新增 2 条为 LyricsApplySheet 既有性能提示）；encoding(584)/invalidation(469)/schema/silent-catch(86)/V1-V2(469) 全过；单测 629/629（Failure 0 / Error 0）。
- 待人工验收：播放中点击下一首/点击其他歌曲，老歌曲徽标保持暂停图标直接淡出、无播放图标闪现，新徽标以暂停图标出现；暂停状态切歌与暂停/恢复切换动画不变；列表/网格/详情/队列/分组/歌词应用选择器均验证；自然播完自动下一首若仍有中间帧闪烁需另行评估 `AudioService` 完成回调时序。

## 调整：歌曲信息页「歌词来源」不再显示（译）（音）（已完成自动验证）

- `viewmodel/SongInfoPresenter.ets`：`lyricsSource()` 的 `api` 分支简化为只取来源名（空名回退 `source_online_lyrics`），移除网易云/QQ 的翻译/罗马音徽标拼接与 `hasLyricsTranslation`/`hasLyricsRomaji` 导入；本地/未加载/已清除/云同步分支不变。
- `lyrics_translation_badge`/`lyrics_romaji_badge` 资源与 `SongActionSheet.sourceLabel()` 子菜单标注保留未动。
- 验证：`devecocli check arkts` 1 file 0 errors；`devecocli build` BUILD SUCCESSFUL（exit 0）；`check lint --incremental` Errors 0；encoding(584)/invalidation(469)/schema/silent-catch(86)/V1-V2(469) 全过；无单测覆盖该 Presenter（沿用上轮 629/629）。
- 待人工验收：网易云/QQ 来源歌曲打开歌曲信息页，「歌词来源」仅显示来源名，无「（译）」「（音）」；本地歌词路径行与「歌词来源」子菜单标注不变。

## 调整：删除歌词菜单「显示翻译」「显示罗马音」旁的（实验功能）（已完成自动验证）

- `pages/index/sheets/SongActionSheet.ets`：翻译/罗马音两行移除 `lyrics_experimental` 小字与其外层 `Row` 包装，保留标题与开关；布局对齐桌面歌词行。
- `resources/base|en_US/element/string.json`：删除已无引用的 `lyrics_experimental` 文案（「音量自动增益（实验功能）」保留）。
- 验证：`devecocli check arkts` 1 file 0 errors；`devecocli build` BUILD SUCCESSFUL（exit 0）；`check lint --incremental` Errors 0；encoding(584)/invalidation(469)/schema/silent-catch(86)/V1-V2(469) 全过。
- 待人工验收：歌词菜单「显示翻译」「显示罗马音」旁不再显示「（实验功能）」/「(Experimental)」，行高与开关位置正常。

## 调整：系统通知已开启时隐藏设置页通知管理入口（已完成自动验证，待人工验收）

- 新增 `common/NotificationSettingsRules.ets`（`shouldShowNotificationManagement`）：系统通知已开启时隐藏，未开启/状态未知保留；新增 `NotificationSettingsRules.test.ets` 2 条并注册到 `List.test.ets`。
- 新增 `viewmodel/NotificationSettingsState.ets`（`@ObservedV2` 单例 + `@Trace enabled`）：`refresh()` 调用 `importNotificationService.readEnabledSync()`（`notificationManager.isNotificationEnabledSync()`，异常降级 false，保留入口）。
- `ImportNotificationService` 新增 `readEnabledSync()` 与 `openSettingsAndWait()`（`openNotificationSettingsWithResult` 窗口关闭后更新 `enabled`，异常回退既有 `openSettings()`；既有 `openSettings()` 未改）。
- `SettingsPage`：`aboutToAppear` 刷新状态；单栏/双栏两处用 `notificationSettingsState.showManagement()` 条件包裹整个 `NotificationSection`。
- `PlayerViewModel`：`openNotificationSettings()` 改用 `openSettingsAndWait()` 并在成功后刷新状态（失败仍 Toast `notification_management_failed`）；`onForeground()`/`onPageShown()` 增加 `notificationSettingsState.refresh()`。
- 验证：`devecocli check arkts` 7 files 0 errors；`devecocli build` BUILD SUCCESSFUL（exit 0）；`check lint --incremental` Errors 0（17 warning / 1 suggestion 基线）；encoding(584)/invalidation(469)/schema/silent-catch(86)/V1-V2(469) 全过；单测 629/629（+2 新增）。
- 待人工验收：通知关闭时显示「通知」分组与通知管理入口；点击进入系统通知管理开启通知并关闭窗口后，分组当场隐藏且下方无空白；重开设置保持隐藏；系统关闭通知后回前台/重开设置分组恢复；竖屏单栏与横屏双栏一致；开启通知时导入/同步通知正常发布。

## 修复：登录框返回手势与键盘一起退出（已完成，自动验证通过）

- `WebDavImportController` 新增 `@Trace authPromptEditing`；登录框用户名/密码输入框 `onFocus/onBlur` 同步焦点状态，打开/关闭登录框时复位。
- `Index` 的 `bindContentCover` 增加 `onWillDismiss`：
  - 输入框有焦点或 `keyboardHeight > 0` 时，返回手势只调用 `clearFocus()` 收键盘，保留登录框；
  - 键盘关闭后再次返回才 `cancelAuthPrompt()` 并 `action.dismiss()`。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- 待人工验收：键盘弹起时第一次返回只收键盘；第二次返回关闭登录框。

## 调整：登录框键盘避让过渡动画（已完成，自动验证通过）

- `WebDavLoginPrompt` 新增 `@Local keyboardOffset` 与 `@Monitor('keyboardHeight')`：
  键盘高度变化时用 `animateTo({ duration: 220, curve: Theme.EASE })` 把卡片位移从 0 平滑过渡到 `-keyboardHeight / 2`（键盘收起时反向回 0）。
- 根 Stack 不再用 `padding` 直接收缩，改为卡片 `.translate({ y: keyboardOffset })`，避免整块内容瞬间跳动。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- 待人工验收：键盘弹起/收起时登录卡片平滑上移/回落，过渡中不抢输入焦点。

## 调整：登录框遮罩淡入淡出（已完成，自动验证通过）

- `Index` 的 `bindContentCover` 增加 `modalTransition: ModalTransition.ALPHA`，取消默认的底部上滑/下滑转场，遮罩与卡片改为透明度渐变动画。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- 待人工验收：打开/关闭登录框时不再从屏幕下方飞入/飞出，只做淡入淡出。

## 修复：登录框遮罩不透明（已完成，自动验证通过）

- 全模态 `bindContentCover` 的窗口背景无法透出底层页面，`ModalTransition.ALPHA` 下遮罩呈不透明。
- 登录框改回页面内兄弟层（`Index` 根 Stack 中条件渲染，`zIndex(20)`），遮罩 `Theme.MASK_52` 直接叠在曲库页上，可透出底层内容。
- `WebDavLoginPrompt` 根节点/遮罩保持 `HitTestMode.Default`（子输入框可命中、遮挡底层兄弟），登录框带 `TransitionEffect.OPACITY` 220ms 淡入淡出。
- 返回手势改由 `Index.onBackPress` 两步处理：输入框有焦点或键盘高度 > 0 时先 `clearFocus()` 收键盘，再次返回关闭登录框。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- 待人工验收：遮罩半透明可见底层曲库；输入、键盘、第一次返回收键盘、第二次返回关闭、淡入淡出正常。

## 修复：曲库 Tab 长按拖拽排序失效（已完成，自动验证通过）

- 根因：`components/library/LibraryTabs.ets` 的 `ForEach` 条目生成器把 NAS/非 NAS 分支放在顶层 `if/else`，每轮根节点是 `IfElse` 而非单个 `ListItem`；`ForEach.onMove` 的拖拽管理器要求每个条目恰好一个 `ListItem` 根节点，导致拖拽未挂载。
- 修复：条目改为无条件一个 `ListItem`，模式判断移入 `ListItem` 内部（NAS 用 `Row` 包裹 `TabLabel`，其余直接 `TabLabel`）；`nasTabWidth` / `nasItemMargin` 驱动的收缩/展开与裁剪语义不变，`.onMove` 回调体未改。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- `node scripts/check-v1-v2.mjs --check`：347 文件，0 violation。
- 待人工验收：曲库顶栏长按标签可拖动换位；NAS 标签显隐时宽度/边距仍平滑收缩；点击切换与排序持久化无回归。

## 调整：NAS 标签页右下角徽标切换动画（已完成，自动验证通过）

- `CloudStateBadge` 增加可选 `overrideIconName` / `overrideAccessibilityText`：
  - override 非空时优先显示覆盖图标与文案，即使 `state === HIDDEN` 也保持可见；
  - `@Monitor('state', 'overrideIconName', 'overrideAccessibilityText')` 统一走既有 `playAppear`/`playDisappear` 状态机，图标变化时先缩小淡出再切换并回弹出现；
  - 无 override 时行为与原云徽标一致，其他标签页不受影响。
- `SongRow` / `SongCard`：移除 `NasBadge`/`DownloadBadge` 条件分支，单个 `CloudStateBadge` 通过 override 在 `externaldrive-3` 与 `download` 间切换。
- `CollectionRow` / `CollectionCard`：下载覆盖与云状态合并到单个 `CloudStateBadge`，通过 override 显示 download；下载结束恢复云状态/淡出。
- 删除已无引用的 `DownloadBadge.ets`、`NasBadge.ets`。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- V1/V2（345）、失效层（345）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测 441 run / 0 failure / 0 error / 441 pass。
- 待人工验收：NAS 歌曲行/卡片来源 ↔ 下载徽标动画；NAS 连接行/卡片云状态 ↔ 下载徽标动画；其他标签页云徽标动画无回归。

## 调整：一级页面排序持久化（已完成，自动验证通过）

- 新增 `pages/index/LibrarySortStorage.ets`：
  - 歌单排序字段 `libraryPlaylistSortMode`（仅 0 名称/1 创建时间，非法归一为名称）与方向 `libraryPlaylistSortAscending`；
  - 分组页方向按 `LibraryView` 下标存 key `libraryGroupSortAsc:<mode>`，分别读取/保存专辑、歌手、文件夹、NAS 连接，默认均为升序。
- `LibraryViewState.groupSortAscending` 由单个共享布尔改为 `boolean[]`，四个一级分组页各自独立。
- `Index`：
  - 启动时在首次同步前加载歌单与分组排序状态；
  - `toggleGroupSort()` 只翻转当前标签方向并写回缓存；
  - `applyPlaylistSort()` 选择字段/翻转方向时同时写回缓存；
  - `headerSortAscending()`、分组缓存 key、NAS 连接分组（列表/空态/搜索/单连接自动进入）全部按对应 mode 取方向。
- `IndexListHost.getGroupSortAscending` 改为 `(mode: number) => boolean`，`IndexListPresenter.buildGroups(mode)` 按当前 mode 读取。
- 二级页继承一级页排序本轮未改（按用户要求先做一级持久化）。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- V1/V2（346）、失效层（346）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测 441 run / 0 failure / 0 error / 441 pass。
- 待人工验收：歌单一级字段/方向重启保持；专辑/歌手/文件夹/NAS 连接各自方向独立且重启保持；NAS 连接列表方向只跟随 NAS 自己的状态。

## 调整：一级/二级切换排序图标翻转动画（已完成，自动验证通过）

- `PlayAllHeader` 移除 `sortScaleY` 与 `@Monitor('sortAscending')` 显式动画，改为：
  - 排序 `TapButton` 外包一层 `Row`，`Row.scale({ y: sortAscending ? -1 : 1 })` + `.animation({ duration: SORT_FLIP_ANIM_MS, curve: Theme.EASE })`；
  - 按下缩放仍由 `TapButton.scale(sortPressScale)` 独立承担，两个缩放互不干扰。
- 一级/二级切换导致 `sortAscending` 变化时由隐式动画平滑翻转；同方向切换不触发动画；点击排序仍翻转。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- 待人工验收：进入/返回二级页且排序方向变化时图标平滑翻转；按下缩放与点击排序无回归。

## 调整：二级菜单排序持久化（已完成，自动验证通过）

- 新增缓存 key：`libraryDetailSortMode:<mode>`、`libraryDetailSortAsc:<mode>`（下标对应 `LibraryView`）。
- `LibrarySortStorage.ets` 新增：
  - `loadDetailSortModes()` / `loadDetailSortAscending()`：默认 `-1` 继承、方向升序；
  - `saveDetailSort()`：按分类校验合法字段后写入缓存（歌单/文件夹/歌手允许标题/添加时间/最近播放/播放次数；专辑额外允许音轨号；NAS 允许远端顺序/添加时间/标题；非法值回退 `-1`）。
- `Index` 启动时加载 `detailSortModes` / `detailSortAscending`；`setDetailSort()` 写入缓存。
- NAS 保留原有逻辑：每次进入 NAS 仍由 `applyNasEntrySortMode()` 重置为远端顺序，首次进入方向升序；其他二级页（歌单/专辑/歌手/文件夹详情）排序跨重启恢复。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- V1/V2（346）、失效层（346）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测 441 run / 0 failure / 0 error / 441 pass。
- 待人工验收：专辑/歌单/歌手/文件夹详情排序字段与方向重启保持且互不影响；NAS 进入仍重置远端顺序；未设置的分类继续继承一级歌曲排序。

## 调整：管理按钮与全选按钮切换动画（已完成，自动验证通过）

- `PlayAllHeader` 用固定 `HIT_SIZE` 的 `Stack` 同时挂载管理（`checklist`）与全选（`select-all`）两个 `TapButton`：
  - 新增 `manageButtonOpacity/Scale`、`selectAllButtonOpacity/Scale`，`aboutToAppear` 按 `manageMode` 初始化，避免首次误播。
  - `@Monitor('manageMode')` 用 180ms `Theme.EASE` 交叉过渡：管理图标淡出缩小，全选图标淡入放大；退出反向。
  - 隐藏按钮 `opacity=0` + `HitTestMode.None` + `accessibilityLevel('no')`；全选按下缩放仍独立乘在 `selectAllButtonScale` 上。
  - `showManage=false && manageMode=false` 不渲染 Stack，不产生空白占位。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- V1/V2（346）、失效层（346）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测 441 run / 0 failure / 0 error / 441 pass。
- 待人工验收：点击管理进入管理页时管理图标淡出、全选图标淡入；退出反向；全选按下缩放与点击行为正常。

## 修复：管理按钮无法点击进入管理页（已完成，自动验证通过）

- 根因：`HitTestMode.None` 只让外层自定义组件自身不参与命中，`TapButton` 内部 `Button` 仍可响应；上层透明的全选按钮拦截了管理按钮点击。
- 修复：`PlayAllHeader` 中管理按钮 `disabled: this.rootActionsDisabled || this.manageMode`，全选按钮 `disabled: !this.manageMode`；利用 `TapButton` 内部既有 `enabled(!disabled)` 与 `onClick/onTouch` 判断彻底禁用隐藏按钮，交叉淡入淡出/缩放动画保持不变。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- 待人工验收：点击管理图标可进入管理页；管理页点击全选正常；切换动画保留。

## 调整：NAS 连接角标按连接脏集合刷新（已完成，自动验证通过）

- `CloudBadgeUiState` 新增 `nasConnectionKeys`、`pendingNasConnectionKeys`、`nasConnectionStatusReady` 三个 `@Trace` 字段；NAS 状态直接复用既有 `resolvePlaylistBadgeState(ready, pending, false, uploaded)`，未新增纯函数。
- `CloudLibraryController`：
  - `nasConnectionCloudBadgeState(connectionId, badge)` 改为仅从快照派生，去掉 `cloudSyncService.phase / isEnabled()` 与 `badge.songStatusReady` 读取；
  - 新增 `markNasConnectionsPending(ids)`、`onNasConnectionRemoved(id)`、`reloadNasConnectionStatusFromCloud()`（复用 Host 已刷新的连接列表重建 keys）；
  - `handleCloudSyncChanged()` 在包含 `nasconnections` 的成功同步后重载 keys 并清 pending；登录/登出/关闭云同步复位三项字段。
- Host 桥接：`CloudLibraryHost`/`PlayerHostContext`/`PlayerHosts`/`PlayerViewModel` 增加 `getNasConnectionIds`；`WebDavImportHost` 增加 `markNasConnectionsPending`、`removeNasConnectionState`。
- `WebDavConnectionStore.save()` 复用既有内容比较返回 `changed`；`WebDavConnectionRepository.save()` 记录 `changed`；`WebDavImportController` 在保存/登录框保存/删除/强制上传四处标脏或清理。
- `SongListView.GroupItem` 两处传入 `group.key` 计算连接角标；下载 override 与加载态不变。
- `devecocli check arkts`：当前 CLI 1.3.0 无该子命令（unknown command 'arkts'）。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- V1/V2（346）、失效层（346）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测任务 exit 0（未新增/改动用例）。
- 待人工验收：登录+云同步下 NAS 连接角标首轮 LOADING→UPLOADED；新增/编辑仅该连接 UPLOADING→UPLOADED；删除清理；强制同步全量 UPLOADING→UPLOADED（失败保持 UPLOADING 至下次成功）；断网保存后恢复同步变 UPLOADED；下载图标仍优先；登出/关闭云同步角标消失，重开后 LOADING→UPLOADED。

## 调整：NAS 标签页添加连接保存后直接返回标签页（已完成，自动验证通过）

- 现状确认：NAS 标签页「添加连接」已通过 `requestAddFormOnOpen()` → `WebDavImportController.open()` → `startAdd(true)` 直接进入添加表单（`formAsRoot=true`），打开阶段不经过 NAS 连接管理列表；会落到管理列表的只有保存成功后旧的 `view = LIST` 分支。
- `WebDavImportController.saveConnection()`：保存前记录 `closeAfterSave = formAsRoot`；成功分支复位 `formAsRoot=false`、`phase=IDLE`；根表单保留 `FORM` 视图与 `editingConnection`，交由调用方关闭面板；非根表单仍清空 `editingConnection` 并切 `LIST`。
- `WebDavConnectionFormView` 新增 `@Event onRootFormSaved`：`save()` 在 `await` 前记录 `wasFormRoot = controller.isFormRoot()`，保存成功且原为根表单时在 `busy` 复位后触发。
- `WebDavContentView` 新增并透传 `onRootFormSaved`；`WebDavImportSheet` 传入 `onClose()`（`SheetSession.close()`）关闭整个面板返回 NAS 标签页；`SettingsNasSheet` 不传，保持面板内连接列表行为。
- `devecocli check arkts`：当前 CLI 1.3.0 无该子命令。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- V1/V2（346）、失效层（346）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测任务 exit 0。
- 待人工验收：NAS 标签页添加连接直接显示添加表单（无管理列表）；保存成功面板关闭回标签页且新连接出现；返回/取消关闭面板；测试连接/保存失败停留表单；设置 → NAS 连接管理与从 WebDAV 导入行为不变。

## 修复：冷启动后 NAS 连接角标一直显示同步中（已完成，自动验证通过）

- 根因：`nasConnectionStatusReady` 只在 `handleCloudSyncChanged()`（由 250ms 防抖触发）中根据可变全局状态 `cloudSyncService.phase` / `didLastSyncInclude(TABLE_NAS_CONNECTIONS)` 判断；冷启动全量同步成功后 `pullCloudAudioFromCloud()` 紧接发起 `syncSongFilesNow` 单表同步（以及启动期上传队列的其它单表同步），把 `lastSyncTables` 覆盖为 `['songfiles']`、`phase` 置为 `SYNCING`，导致防抖检查永远跳过 `reloadNasConnectionStatusFromCloud()`；设置页手动同步（全量、结束空闲）才使检查通过，与用户观察一致。
- `CloudSyncService`：`syncListener` 类型与 `setSyncListener` 改为 `((tables: string[]) => void)`；`notifySyncListener()` 传入 `this.lastSyncTables.slice()`（本轮同步表快照）。
- `PlayerViewModel`：sync listener 接收 `syncedTables`，在 `nasImporter.refreshConnections()` 与 `nasConnectionsSeq` 计数之后调用 `cloudLibrary.onCloudSyncSucceeded(syncedTables)`。
- `CloudLibraryController`：新增 `onCloudSyncSucceeded(syncedTables)`，仅当快照包含 `TABLE_NAS_CONNECTIONS` 时立即调 `reloadNasConnectionStatusFromCloud()`（重建 keys、清 pending、置 ready=true）；`handleCloudSyncChanged()` 移除防抖后的 NAS 判断与调用，只保留既有曲库/歌单重载。
- `devecocli check arkts`：当前 CLI 1.3.0 无该子命令。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- V1/V2（346）、失效层（346）、静默 catch（92 marked）、schema（8 表 aligned）全部通过；单测任务 exit 0。
- 待人工验收：登录+云同步下强制停止后冷启动，等待启动同步完成，NAS 连接角标应显示已上传而非一直同步中（无需手动同步）；后台/前台切换不回归；手动同步、连接保存/删除/断网恢复、登出/关闭云同步等角标状态正常。

## 最新任务：平板横屏 SongRow 快速滚动与定位卡顿（已完成自动验证，待真机验收）

### 根因（代码证据）
- 定位：`Index.locateCurrentSong` / `scrollDetailToSong` 直接 `scrollToIndex(i, true, CENTER)`；官方 FAQ「长列表使用scrollToIndex卡顿问题」：smooth 会加载并布局经过的每一项 → 远距离定位一次性构建几十~上百个 SongRow，长帧冻结。二级页路径在 80ms 后从 0 平滑到目标，同理。
- 行创建：每个 SongRow 含 11 个自定义组件（SongEntryView/SongRow/MediaRow/CoverArt/PlayingBadge+2 Icon/CloudStateBadge+1 Icon/心形 Icon/更多 Icon），其中 PlayingBadge 图标层对非当前行常驻但不可见。
- 新行二次渲染：CoverArt 每次挂载都 `await loadDefaultArtwork()`，无封面行先建纯黑 Column 再重建为 Image；缓存已满足的行仍挂 90ms 定时器。
- 滚动中字母高亮变化 → LibraryRootView 重算 SongListView 参数 → `indexLetters()` 每次返回新数组 → AlphabetIndexer `arrayValue` 重置。
- LRU `oldestKey()` 用 forEach 遍历整池取首项（淘汰时 O(n)）。
- 未改动（风险/需真机）：MediaRow `onAreaChange` 写 `trailingHeight`（默认 40 ≠ 实测约 44，每个新行多一次布局）；`fadingEdge` 离屏渲染；@ReusableV2 复用。

### 实现
- 新增 `common/library/LocateScrollPlan.ets`：`planLocateScroll()`，目标超出可见范围一屏以上时先无动画跳到目标前/后一屏，再 `LOCATE_SMOOTH_AFTER_JUMP_MS=34` 后平滑居中；`Index.locateScrollTo()` 统一歌曲页与二级页（分组/歌单/NAS），带令牌防旧任务覆盖；失败 Toast/图标逻辑未动。
- `Icons.ets` 导出 `iconSymbol/iconFontWeight/iconTranslateX/Y`，Icon 行为不变；SongRow 心形/更多、PlayingBadge、CloudStateBadge 改直接 SymbolGlyph。
- PlayingBadge `contentMounted`：首次可见才构建图标层；CloudStateBadge 隐藏态不建图标。
- CoverArt：`peekDefaultArtwork()` 同步取默认封面；缓存精确命中时跳过 90ms 定时器。
- `Index.indexLetters()` 内容不变时复用数组（`sameStringArray`）。
- `CoverCachePool.oldestKey()` 取首个 key 即返回。

### 自动验证
- build：BUILD SUCCESSFUL（exit 0）；lint：0 error（既有 16 warning/1 suggestion）。
- V1/V2 347 文件 0 violation；失效层 0 violation；静默 catch 92 marked / 0 unmarked。
- 单测 448/448 通过（新增 `LocateScrollPlan.test.ets` 7 条）。
- 未做真机帧率采集（UI 操作需用户许可）。

### 待人工验收
1. 平板横屏歌曲页 SongRow 快速甩动：掉帧明显减少（可用 DevEco Profiler Frame 或 `hidumper -s RenderService -a "fps <窗口>"` 对比改前后）。
2. 歌曲页滚到顶部后点定位（当前歌在列表末尾）：无长时间卡住，短促平滑后居中；反方向同理。
3. 专辑/歌手/文件夹/歌单/NAS 在线：根页点定位 → 进入正确二级页并居中；不在列表时 Toast + 失败图标不变。
4. 播放/暂停徽标出现/消失/切换动画、云角标出现/消失动画、收藏心形弹跳正常。
5. 无封面行首帧直接显示默认封面（不闪黑），切横竖屏封面不闪。

## 重构：拆分 struct Index（上帝对象审计 §1，已完成自动验证，待真机冒烟）

- `pages/Index.ets` 4202 → 1200 行：只保留 @Local 绑定、window/pageNav Host、生命周期、@Monitor、onBackPress、封面 morph 计算与 build/@Builder。
- 新增 `pages/index/`：`IndexAssembly`（数据源/滚动器/presenter/控制器装配 + 全部子组件 Host 工厂，经 `IndexPageOps` 访问页面 @Local）、`IndexSearchSortController`、`IndexScrollController`（可见范围/字母跳转/定位，定位逻辑逐字搬移）、`IndexTabsController`、`IndexManageController`、`IndexSheetRouter`、`IndexBrowseController`（二级页/NAS 浏览/元数据/点歌/下拉刷新）、`IndexViewQueries`（纯判定 + `IndexViewQueries.test.ets` 7 条）。
- 未改任何 @Local/@Trace 字段与 @Monitor 路径/顺序；控制器持有的都是不重新赋值的 @ObservedV2 实例引用或普通字段。
- build exit 0；lint 0 error（16 warning / 1 suggestion 既有）；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 455/455。

## 重构：拆分 AudioService（上帝对象审计 §3，已完成自动验证，待真机冒烟）

- `service/AudioService.ets` 2194 → 1163 行：保留 AVPlayer 生命周期/在线源/焦点与混音会话/后台任务/对外回调，公共 API 不变（调用方零改动）。
- 新增 `service/audio/`：`DesktopLyricController`（桌面歌词全部状态与队列）、`CastSessionController`（投播状态机/字段/队列，内部持有既有 `AudioCastController`）、`PlaybackSessionBinder`（AVSession 创建与指令绑定、播放状态/元数据写入器、卡片快照与歌词行节流）、`PlaybackSessionRules`（纯函数 + `PlaybackSessionRules.test.ets` 5 条）。
- 三者经 `DesktopLyricHost` / `CastSessionHost` / `PlaybackSessionHost` 读写 AudioService 的 state/position/duration/token/currentSong；投播分支的 token 校验、updateSessionState 与 cast 切换顺序、音频会话串行队列、seek 超时/卡片歌词节流计时器均逐字搬移。release 与非投播路径未新增 await 让出点。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 460/460。
- 待人工验收：投播开始/切换设备/断开回本机、投播中切歌/seek/暂停；桌面歌词开关、前后台切换、用户关闭气泡；服务卡片播放态与歌词行；退出应用后卡片停在暂停态。

## 重构：拆分 PlayerViewModel pass 1（上帝对象审计 §2，只搬方法，已完成自动验证，待真机冒烟）

- `viewmodel/PlayerViewModel.ets` 2792 → 2552 行；全部 @Trace/@Computed/@Monitor 声明与 public 成员名不变（脚本比对：67 条装饰器行逐行一致，public 158→158）。
- 新增 `viewmodel/controllers/`：`PlaybackPreferencesController`（响度平衡/倍速/播放模式/混音/桌面歌词开关持久化与下发）、`StatsSortScheduler`（统计重排防抖，原 PLAYER_CACHE_STATE 的 3 个统计字段迁入）、`FolderAutoSyncScheduler`（自动同步开关持久化、调度/15s 节流/冷启动补触发）、`LyricsUiSignalController`（外部 .lrc 队列、歌词居中/重建序号、后台脏标记）、`PlayerPreferenceRules`（纯函数 + `PlayerPreferenceRules.test.ets` 6 条）。
- 经 `PlayerHostContext` 新增成员 + `buildPlayerHosts` 新增 4 个 host 接入；4 个协作者在 `hosts` 之后、`lyrics` 之前按既有方式构造。init/onBackground/onForeground/release 步骤顺序不变。
- 未拆：卡片命令（早已是 `CardCommandController`）、云 UI 桥接（监听器是跨控制器编排，非纯映射）、在线播放/播放状态机/计数（范围外）。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 新/改文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 466/466。

## 重构：拆分 CloudAudioController（上帝对象审计 §9，已完成自动验证，待真机冒烟）

- `viewmodel/controllers/CloudAudioController.ets` 971 → 784 行；公共成员 14→14 不变（`recoverPendingUploads`/`reconcileOrphanArtifacts` 改为直接返回 journal 的 Promise，签名不变）；`CloudAudioHost` 与 `PlayerHosts` 未改。
- 新增 `CloudTransferGate`（仅 Wi-Fi 检查、空间查询/判定）+ `CloudTransferRules`（纯函数）；`CloudUploadJournal`（pending 保存/清除/移除、回滚、中断恢复、孤儿清理、账号重置标记）+ `CloudUploadJournalRules`（纯函数）。
- 未抽：云端配额（`CLOUD_STORAGE_FULL` 分支与回滚/返回交织，仅一行比较）、传输进度/后台任务/通知、下载去重 Map、上传 token。
- 单测新增 `CloudTransferRules.test.ets`（4）、`CloudUploadJournalRules.test.ets`（6），476/476。build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；`as` 4=4，await 60=60。

## 重构：拆分 LyricsController（上帝对象审计 §8，已完成自动验证，待真机冒烟）

- `viewmodel/controllers/LyricsController.ets` 976 → 458 行：保留缓存/状态（cachedLyrics/hasLyrics/rememberLyrics/missed/cleared、refresh/clear/loadFromCache/resetState/resetForCacheClear）与加载编排（loadLyrics/ensureLyricsForSave/ensureLyricsForCurrent）；公共成员 26→26，签名不变，调用方零改动（`LyricsHost` 移到 `LyricsHost.ets`，由 LyricsController 重新导出）。
- 新增：`LyricsHost`（host 接口 + 共享请求代际 `LyricsRequestSession`）、`LyricsTimelinePresenter`（解析/时间轴/播控输出，持有 lyricsRaw）、`LyricsCloudSyncBridge`（合并/回填/按需拉取/手动拉取/写入排队/云可用判定）、`LyricsOnlineSearch`（多源检索 + 在线会话内存 `OnlineLyricsMemory`）、`LyricsLocalFiles`（.lrc 选择/应用、偏移读写）、`LyricsRules`（纯函数 + `LyricsRules.test.ets` 7 条）。
- 未改：await 位置/数量（15=15）、`as` 9=9、token/曲目校验、云合并与本地缓存写入顺序、Toast/日志文案。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 483/483。

## 重构：拆分 WebDavImportController（上帝对象审计 §6，已完成自动验证，待真机冒烟）

- `service/webdav/WebDavImportController.ets` 1113 → 448 行：保留全部 26 个 `@Trace`（逐字未改）与 57 个公共成员（名称/签名不变）；UI 状态机（open/ensureOpen/refreshConnections/handleBack/closeBrowse/startAdd/startEdit/resetBrowsing/cancel）、`pullFromCloud`/`forceUploadConnections`、完成/进度查询留在本类；其余为薄委托（直接返回子控制器 Promise，不新增 await）。
- 新增：`WebDavImportCore`（enum/`WebDavImportHost` 迁入并由控制器重新导出；`WebDavImportUiState` 接口由控制器 `implements`；共享会话代际/取消标记/活动连接与客户端/formAsRoot/retiredConnections + 错误映射与 Toast）、`WebDavConnectionController`（密码状态/登录框/保存/测试/删除）、`WebDavBrowseController`（connectAndBrowse/enter/goParent/refresh/loadPath + pathStack）、`WebDavDownloadController`（下载导入/排队/取消/临时文件/后台任务/完成标记）、`WebDavStreamRules`（纯函数 `findSavedWebDavConnection`/`isSelfSignedTlsFor` + `WebDavStreamRules.test.ets` 5 条）；`WebDavConnectionRepository.streamSourceFor()` 承接 `resolveStreamSource`。
- `as` 8=8、await 29=29（控制器+仓库）；@Trace/@Computed/@Monitor 声明行 0 改动；UI 文件 0 改动。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 488/488。

## 重构：CacheService 窄接口化（上帝对象审计 §7，已完成自动验证，低风险）

- `service/CacheService.ets` 885 → 887 行；方法体零改动，公共成员 102→102；仍为组合根与跨域协调（init/迁移、getLoadStatus、clearAll、flush/flushSync）。
- 新增窄接口（签名与 CacheService 一致，默认参数在接口中写为可选）：`common/SettingsAccess`（extends PreferenceAccess）、`service/cache/` 下 `SongLibraryStore`（含 hasFile/isOwnedAudioPath/deleteSong）、`PlaylistStore`、`PlayStatsStore`、`BlockedSongsStore`、`LyricsCacheAccess`、`CoverCacheAccess`（extends CoverAccess）、`CloudAudioFileStore`、`AudioImportAccess`；`CacheService implements` 全部。
- `LyricsSource` 类移到 `service/cache/LyricsSource.ets`，CacheService `export { LyricsSource }` 保持原导入路径。UUID 工具移到 `common/IdUtil.ets`，`CacheService.newUuid/isUuid/newSongId` 保留为一行委托；`IdUtil.test.ets` 5 条（仅 isUuidFormat）。
- 消费方仅改类型注解 11 个：LibrarySortStorage/LibraryTabStorage/FolderAutoSyncScheduler/MusicFolderRegistry/PlaybackPreferencesController → SettingsAccess；LyricsCloudSyncService/LyricsCloudSyncBridge/LyricsOnlineSearch/LyricsController（仅字段，构造参数仍为 CacheService）→ LyricsCacheAccess；TrackNumberController → SongLibraryStore；SongIdDebugService 局部变量 → PreferenceAccess。其余需两个以上接口或为组合根的保持 CacheService。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动/新增文件 0 问题；V1/V2、失效层、静默 catch、schema 全过；单测 493/493；`as` 11=11、await 1=1。
- 下一步（可选）：多接口消费方（SongCleanupService、CloudUploadJournal、PlayStatsController 等）如需继续收窄，可考虑为其定义组合接口，再逐个迁移。

## 重构：拆分 CloudLibraryController（上帝对象审计 §5，已完成自动验证，待真机冒烟）

- `viewmodel/controllers/CloudLibraryController.ets` 1506 → 997 行：保留账号事件、上传（songmeta/歌单推送/删除/预推）、拉取/强同步、同步后重载编排（reloadCloudLibrary/reloadAfterCloudSync/onCloudSyncSucceeded/媒体修订号复查）；公共成员 41→41，签名不变（refreshCloudFileStatusFromDb/refreshCloudAudioUsage/loadContinuationCandidates 改为直接返回子对象 Promise）；`CloudLibraryHost` 移到 `CloudLibraryHost.ets` 并由控制器重新导出，PlayerHosts/PlayerViewModel/ContinuationController 零改动。
- 新增：`CloudBadgeSnapshot`（badge/copy/patch/touch + 全部角标查询与标记 + refreshCloudFileStatusFromDb/refreshCloudFileKeys/refreshCloudAudioUsage/updateSyncBadge；经 host.get/setCloudBadge 写同一个 CloudBadgeUiState，无副本）、`CloudLibraryReconciler`（删除对齐/音频对齐，持有 reconcilingDeletedSongs）、`CloudPlaylistMerger`（applyCloudPlaylistMerge，与控制器共享 pendingPlaylistIds 实例）、`CloudContinuationLoader`（接续候选/落地）、`CloudLibraryRules`（纯函数 + `CloudLibraryRules.test.ets` 9 条）。
- `as` 5=5、await 70=70；@Trace/@Computed/@Monitor 0 改动；bump 点 7=7（library 6、playlist 1），顺序与 saveSongs/rebuildSongIndex 相对位置逐字保留。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 502/502。

## 重构：CloudSyncService 下沉逐表 API（上帝对象审计 §4，已完成自动验证，待真机冒烟）

- `service/CloudSyncService.ets` 1720 → 1644 行：保留配置/开关/缓存状态、账号绑定与恢复、调度（syncNow*/scheduleSync/mergePendingSync/waitForSyncIdle/syncTableBatch/runCloudSync/看门狗/cloudChangeWatcher）、防抖 uploadQueue、表注册（ensure*/registerCloudTables）、进度/状态发布；公共成员 81→81，签名不变，调用方零改动。
- 新增 `service/cloud/CloudTableApi.ets`（309 行）：持有 deleteStore/uploadStore/songFileStore/songMetaStore/memberCoverStore/lyricStore 与 CloudPlaylistDeleteQueue，按表族分段（歌单/成员、songmeta/songfiles、封面、歌词、屏蔽名单、查询）；`upsertBlockedStates` 方法体整体迁入。共享状态经 `CloudTableApiHost`（init/getStore/setContext/scheduleSync/syncNow/has*/ensure*/owned keys/待删队列落盘）回调 CloudSyncService，不复制。
- 新增 `CloudTableApiRules.ets`（`selectWritableBlockedStates`）+ `CloudTableApiRules.test.ets` 4 条。CloudPlaylistDeleteQueue 未改（改动会带出 2 个既有 await-thenable lint Error）。
- `as` 11=11、await 44=44；scheduleSync/syncNow 触发点 6 处 1:1 迁移（delete/lyric store NATIVE_FIRST fire-and-forget、3 处 scheduleSync、blockedstates await syncNow）。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 506/506。

## 重构：PlayerViewModel 第 2a 轮（上帝对象审计 §2，已完成自动验证，待真机冒烟）

- `viewmodel/PlayerViewModel.ets` 2552 → 2461 行（HEAD 2792）；@Trace/@Computed/@Monitor 声明行 67=67 逐字一致；公共成员 158=158（shareSong/saveSongAs/saveOnlineCover 去掉 async 改为直接返回控制器 Promise，类型不变）。
- 新增 `controllers/OnlinePlaybackController.ets`（193）：playNasOnline/isOnlinePlayback/saveOnlineCover/notifyOnlineCoverChanged/setOnlineSong/startOnlineTarget/playOnlineIndex/nextOnline/previousOnline/leaveOnlineMode；`onlineSessionToken` 随迁（仅被迁出代码使用）；`onlineQueue` 实例仍由 VM 持有并注入共享。toggle/resume/next/previous/previousTrack/handleCompleted/handlePlayError/playIndex/playSongById 的在线分支点留在 VM，仅调用改为 `this.onlinePlayback.xxx()`。
- 新增 `controllers/SongShareController.ets`（80）：shareSong/saveSongAs。
- `init()` 拆为 VM 私有步骤：initPlatformServices → (try) loadLibraryState → attachCloudListeners → restoreSortAndPlaybackSettings → initFolderAndSourceState → restoreLastSession → attachAudioSession → `initialized = true` → scheduleDeferredWork；展开后 193 行语句与原 init 逐行一致。confirmNotificationPermission 未动。
- PlayerHostContext/PlayerHosts 新增 10 个 host 成员与 onlinePlayback/songShare 两个 host。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch、schema 全过；单测 506/506；`as` 6=6、await 23=23。
- 下一步（2b 可选）：云 UI 桥接、卡片命令、播放统计包装。

## 重构：MusicFolderSyncController.syncOneMusicFolder 拆步骤（上帝对象审计 三级，已完成自动验证，待真机冒烟）

- `viewmodel/controllers/MusicFolderSyncController.ets` 943 → 939 行；`syncOneMusicFolder` 410 → 192 行（所有 await 仍在本方法内，步骤方法全部同步：acceptFolderScan / collectScannedKeys / indexExistingSongs / claimScannedKey / noteBlockedSeen / recordRefreshedSong / recordMovedSong / pickStatsMoveCandidate / recordImportedSong / partitionFolderSongs / commitFolderSongs / resetPlaybackAfterCurrentRemoved / uploadFolderAdditions / fillFolderSyncResult）。公共成员 7=7，`as` 6=6、await 23=23、async 6=6。
- 新增：`FolderSyncRun`（单次运行状态普通类）、`FolderSidecarLyricsImporter`（侧车 .lrc 导入 + 云端补写；窄宿主 `FolderSidecarLyricsHost`，`FolderSyncHost extends` 它，成员不变）、`FolderSyncRules`（纯函数 + `FolderSyncRules.test.ets` 6 条）。
- 展开自检：步骤方法回填后与 HEAD 语句逐行一致，差异仅为局部变量→`run.` 字段、参数改名、纯函数替换、侧车调用合并、size/mtime 候选查找移入 `pickStatsMoveCandidate`、阶段注释。bump/save 点 9=9，相对顺序不变。
- build exit 0；lint --incremental 0 error（16 warning / 1 suggestion 既有）；全量 lint 改动文件 0 问题；V1/V2、失效层、静默 catch（92 marked）、schema 全过；单测 512/512。
- 未动：`runMusicFolders` 第二轮删除、Toast 结果展示（已是独立小方法）。

## 修复：NAS「添加连接」箭头右侧净空与已保存连接不一致（已完成自动验证，待人工视觉验收）

- 根因：已保存 NAS 连接用 `CollectionRow`（`trailingInset` 默认 0）；末尾「添加连接」的 `AddPlaylistTile.ListTrailing` 把右侧内边距硬编码为 `Theme.PAGE_PADDING`（16vp），箭头相对已保存连接左移 16vp。
- `components/library/AddPlaylistTile.ets:18` 新增 `@Param trailingInset: number = 0`（与 `CollectionRow` 默认值对称），`:71` 改为 `.padding({ right: this.trailingInset })`。
- `pages/index/components/PlaylistsView.ets:165` 的 `AddPlaylistTile` 显式传 `trailingInset: Theme.PAGE_PADDING`，与同页 `CollectionRow`（`:98`）保持一致，歌单页视觉不变；NAS 调用处 `SongListView` 不传，取默认 0 与同列表已保存连接对齐。
- `devecocli check arkts`：当前 CLI 1.3.0 无该子命令。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 2 suggestion，均既有，改动文件无问题）。
- 待人工验收：NAS 标签页列表布局下「添加连接」箭头右边缘与上方已保存连接行箭头对齐；歌单页列表布局「新建歌单」箭头与歌单行仍对齐且位置不变；NAS/歌单网格布局、搜索态、管理模式无变化。

## 调整：删除编辑连接表单「本机已保存密码；留空保留」提示（已完成自动验证，待人工视觉验收）

- `pages/index/sheets/webdav/WebDavConnectionFormView.ets`：`passwordStateHintText()` 移除 `WebDavPasswordState.LOCAL` 分支，本机已保存密码时不再显示密码输入框下方提示；`EMPTY` / `NOT_SYNCED` 提示与占位文案 `webdav_password_keep`（「留空则沿用已保存密码」）保持不变。
- `resources/base/element/string.json`、`resources/en_US/element/string.json`：同步删除已无引用的 `webdav_password_local_hint` 文案。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 2 suggestion，均既有）。
- 待人工验收：编辑已保存密码的连接，密码框下方不再出现「本机已保存密码；留空保留」；密码未同步提示仍正常；表单密码框下方已移除「空密码（该连接不需要密码）」提示（新连接与编辑空密码连接均不显示）；保存/测试/取消连接行为不变。

## 质量收口 Slice 0：基线验证（已完成）

- 基线提交：`54b9bef chore: snapshot workspace before quality cleanup`（工作区除未跟踪的 `.ai/evidence/` 外干净；evidence 截图未纳入提交）。
- 构建：`devecocli build` exit 0，BUILD SUCCESSFUL。
- 静态门禁：V1/V2 414 files 0 violation；invalidation 414 files 0 violation；silent catch 92 marked / 0 unmarked；schema 8 表 aligned。
- 单测：544/544 通过（Tests run: 544, Failure: 0, Error: 0），`hvigorw ... test` exit 0。
- `scripts/gate.ps1`：当前可正常执行，exit 0（`check arkts` 414 files 0 errors / 20 warnings；build 成功；4 个 node 门禁通过）。旧记录“CLI 无 check arkts 子命令”已过时。
- 全量 lint 基线（`devecocli check lint --format json`，19 files checked，34 issues）：
  - Errors 7，全部为 `@typescript-eslint/await-thenable`：
    - `entry/src/main/ets/service/cloud/CloudPlaylistDeleteQueue.ets:46,57`
    - `entry/src/main/ets/service/DefaultCoverService.ets:65,123`
    - `entry/src/main/ets/service/ImportNotificationService.ets:65`
    - `entry/src/main/ets/service/webdav/WebDavOnlineMetadataController.ets:314,514`
  - Warnings 21 / Suggestions 6（既有，保留为基线不修）。
- 行数基线：PlayerViewModel 2687、CloudSyncService 1565、IndexAssembly 1189、AudioService 1164、CloudLibraryController 1009、MusicFolderSyncController 953、LyricsPage 858、CloudAudioController 804、GridSurface 215、ListSurface 103。
- 备注：`devecocli check arkts` 在当前 CLI 可用覆盖 414 文件；`check lint --incremental` 在干净工作区 Files checked 0；全量 lint 的 `Files checked` 仅 19 且退出码恒 0，判定以 JSON 的 `severity=Error` 计数为准。

## 质量收口 Slice 1：注释乱码修复 + 编码门禁（已完成）

- 新增 `scripts/check-encoding.mjs`：扫描 `entry/src/main/ets` 与 `entry/src/test` 下 `.ets/.ts` 的 U+FFFD（`�`），命中输出 `路径:行:列` 并退出 1。
- 扫描结果 114 行 / 2 文件：`viewmodel/PlayerViewModel.ets` 108 行、`viewmodel/controllers/PlaybackNavigator.ets` 6 行；全部为注释行。
- 逐行恢复注释中文（补齐被截断的词语与句末标点），未改动任何代码/装饰器/字段/字符串；`@Trace/@Monitor/@Computed/@Local/@Param` 计数前后一致（PlayerViewModel 82=82，PlaybackNavigator 0=0）；`git diff` 校验全部改动行均为注释行。
- 验证：`devecocli build` exit 0；`check lint --incremental` 0 error（16 warning/1 suggestion 既有）；V1/V2、失效层、静默 catch（92 marked）、schema、encoding 门禁全过；单测 544/544（Failure 0）。
- 后续：`scripts/gate.ps1` 加入 encoding 门禁在 Slice 2 处理。

## 质量收口 Slice 2：gate.ps1 补强 + 全量 lint error 清零（已完成）

- `scripts/gate.ps1`：原 `check arkts` 实际可用（414 files 0 errors），保留该步；新增 `devecocli check lint --incremental` 与 `node scripts/check-encoding.mjs` 两步，其余步骤不变。验证 `pwsh -NoProfile -ExecutionPolicy Bypass -File scripts/gate.ps1` exit 0。
- 环境注意：PATH 上的 `devecocli` 为 1.3.4（支持 `check arkts` 与 `check lint`）；`%APPDATA%\npm\devecocli.cmd` 为 1.3.0-stable（无 `check arkts`）。gate.ps1 保持直接调用 `devecocli`（PATH 1.3.4）；不要改成优先用 APPDATA 路径。
- 全量 lint error 7 → 0（全部 `@typescript-eslint/await-thenable`）：
  - `service/cloud/CloudPlaylistDeleteQueue.ets:46,57`：`store.beginTransaction()` / `store.commit()` 为同步 API，去掉 `await`（`store.delete` 的 `await` 保留）。
  - `service/DefaultCoverService.ets`：`this.pngPromise = this.writePng(path)` 改为先声明局部 `const pending: Promise<string>` 再 `await pending`（字段仍指向同一 Promise，并发复用不变）；`await image.createImagePacker()` 去掉 `await`（同步工厂，与 `CoverFileStore`/`FormCardService` 一致）。
  - `service/ImportNotificationService.ets:65`：`requestEnableNotification(context)` 结果先赋给显式类型 `const request: Promise<void>` 再 `await request`（规避 lint 重载解析误判，运行期仍为 Promise 重载，行为不变）。
  - `service/webdav/WebDavOnlineMetadataController.ets:314,514`：`image.createImageSource(...)` 为同步工厂，去掉 `await`。
- 全量 lint 复验：Errors 0（该模式仅检查部分文件，`Files checked` 15~19 且退出码恒 0，判定以 JSON `severity=Error` 计数为准）。
- 验证：`devecocli build` exit 0；`check lint --incremental` 0 error；V1/V2、失效层、静默 catch（92 marked）、schema、encoding 全过；`scripts/gate.ps1` exit 0；单测 544/544（Failure 0）。

## 质量收口 Slice 3：系统选择器打开时列表空白（复核结论：已不复现，未改代码）

- 按计划先由用户在当前最新调试包上人工复测：列表布局与网格布局、4 个选择器入口（选择文件导入/选择音乐文件夹导入/选择本地歌词/另存为）、二级详情页（歌手/专辑）与歌单歌曲编辑面板。
- 复测结果：**已经不空白**（选择器打开期间列表行正常显示）。
- 原因：`LibraryPageView` 的 `linearGradientBlur` 已在后续「曲库顶部布局统一」重构中删除；当前 `GridSurface` / `ListSurface` 的 `fadingEdge` 仍保留，未再做代码改动，作为待观察项。
- 文档更新：`docs/system-picker-list-blank-case.md` 顶部状态与第 4 节补充 2026-12-15 复核结论（保留原排查记录供后续参考）。
- 自动验证：本次仅文档改动；沿用 Slice 2 的 build/lint/gates/单测结果（无代码变化）。

## 质量收口 Slice 4：PlayerViewModel 第 2b 轮拆分（已完成）

- `viewmodel/PlayerViewModel.ets`：2687 → 2640 行（node 行计数；-47 行）。`@Trace/@Computed/@Monitor` 声明行 67=67 逐字一致；public 成员 75=75；`as` 4=4、`await` 13=13；`init` 步骤顺序不变。
- 4a 云 UI 桥接：新增 `controllers/CloudUiBridgeController.ets`（94 行）+ `CloudUiBridgeHost`；原 `attachCloudListeners()` 的监听注册、启动补拉、`songsChangedListener` 全部逐字迁入，VM 仅保留一行委托。`hosts/CloudHosts.ets` 新增 `CloudUiHostContext` + `buildCloudUiBridgeHost` 接线；`PlayerHosts` 增加 `cloudUiBridge` 成员。保持 `webdavImporter.refreshConnections() → nasImporter.refreshConnections() → 计数变化 bumpNasConnectionsSeq → cloudLibrary.onCloudSyncSucceeded(syncedTables)` 顺序与 catch 文案不变。
- 4b 进度/计数包装：新增 `controllers/PlaybackProgressController.ets`（122 行）+ `PlaybackProgressHost`；承接 `saveProgress/saveProgressAtStart`、`listenedMs/lastTickMs` 字段、75% 计数阈值常量、`resetForSong/accumulate/finalize/onPlayingStopped`。`saveProgress*` 保留为 VM 内薄委托；`handleTime` 调用 `accumulate`、`handleCompleted` 调用 `finalize`、`onPlayingChange(false)` 调用 `onPlayingStopped`。`recordPlay`/`markRecentPlay` 经 host 回到 `PlayStatsController`，日志文案保持一致。
- 未拆及原因：`loadPlayStats`/`mergeCloudPlayCounts`/`combinedStatForSong` 仅 1~8 行，核心逻辑已在 `PlayStatsController`；`mergeCloudPlayCounts` 与排序/bump 交织，继续保留在 VM 包装，避免额外改动风险。
- 验证：`devecocli build` exit 0；`check lint --incremental` 0 error（16 warning / 1 suggestion 既有）；V1/V2、失效层、静默 catch（92 marked）、schema、encoding 门禁全过（416 files）；单测 544/544（Failure 0）。
- 待人工冒烟：云同步登录/退出/开关/强制同步/上传下载/NAS 角标；播放次数累计、统计排序、上次进度恢复、自然播完行为。

## 质量收口 Slice 5：收窄超宽 Host 接口（已完成）

- `pages/index/components/LibraryPageView.ets`：`LibraryPageViewHost`（39 成员）按职责拆为 `LibraryTabHost`（3：Tabs 回调）、`LibraryDetailHost`（19：二级详情派生值与回调）、`LibrarySelectionHost`（8：多选管理动作）、`LibraryActionHost`（9：页面级搜索/管理/刷新状态与动作）；保留 `LibraryPageViewHost extends` 四个子接口，调用点与组件 `@Param` 类型不变。
- `viewmodel/controllers/ImportController.ets`：`ImportHost`（27 成员）拆为 `ImportUiHost`（4：context/uiContext/showToast/notification 权限）、`ImportProgressHost`（3：isInitialized/isImporting/setImporting）、`ImportLibraryHost`（20：曲库/播放联动口）；`ImportHost extends` 三者，`LibraryHosts`/`PlayerHosts` 的显式类型不变。
- 自检：展开前后接口成员集合一致（LibraryPageViewHost 39=39，ImportHost 27=27；node 脚本比对通过）。
- 验证：`devecocli build` exit 0；`check lint --incremental` 0 error；V1/V2、失效层、静默 catch（92 marked）、schema、encoding 全过（416 files）；单测 544/544（Failure 0）。无运行时行为变化。

## 质量收口 Slice 6：文档与连续性整理（已完成）

- `.ai/state.md`：原 3015 行中的前 2660 行原样归档至 `.ai/archive/state-before-2026-12-15.md`；当前 `state.md` 保留「当前状态摘要」+ 最近约 355 行记录（共约 380 行），未删除内容。
- `docs/god-object-audit.md`：顶部新增「2026-12 更新（质量收口后实测）」：各对象当前行数（Index 1196、AudioService 1164、PlayerViewModel 2640、CloudLibraryController 1009、LyricsController 461、CloudAudioController 804、MusicFolderSyncController 953、WebDavImportController 449、CacheService 465、LyricsPage 858 等）、已完成拆分去向、仍偏大候选（PlayerViewModel/CloudSyncService/IndexAssembly）、Host 接口分组与门禁现状；原审计正文保留为历史记录。
- `.ai/lessons.md`：更新 `FolderSyncGuard.test.ets:18` 已知失败已修复（全量单测 544/544）；更新全量 lint 7 个 error 已清零与判断方式；新增「devecocli PATH 1.3.4 vs APPDATA npm 1.3.0-stable」「注释乱码门禁」两条错题记录。
- `docs/system-picker-list-blank-case.md`：Slice 3 已更新顶部状态与第 4 节复核结论；复核链接/文件说明仍准确。
- 本次仅文档/连续性记录改动，无代码变化；不重跑构建/单测。

## 质量收口 Slice 7：全量回归与交付（已完成）

- `scripts/gate.ps1`：exit 0（`check arkts` 416 files 0 errors；`check lint --incremental` 0 files / 0 defects；build BUILD SUCCESSFUL；encoding 504 files 0 U+FFFD；invalidation 416 files 0 violation；schema 8 表 aligned；silent catch 92 marked / 0 unmarked；V1/V2 416 files 0 violation）。
- 单测：544/544（Tests run: 544, Failure: 0, Error: 0），`hvigorw ... test` exit 0。
- 全量 lint（`devecocli check lint --format json`）：Issues 27，Errors 0，Warnings 21，Suggestions 6（既有基线，保留不修），Files checked 15。
- 工作区：除未跟踪的 `.ai/evidence/`（183MB 历史截图，按计划不纳入提交）外无未提交改动。
- 提交历史（基线起）：`54b9bef`（基线）→ `30a25a3`（Slice 0）→ `eaa2901`（Slice 1）→ `af6dd64`（Slice 2）→ `3516fc3`（Slice 3）→ `99480cb`（Slice 4）→ `a56fa43`（Slice 5）→ `257b1a9`（Slice 6）→ 本记录提交（Slice 7）。
- 待人工验收（≤5 条）：
  1. 云同步：登录/退出、云同步开关、强制同步、上传/下载、NAS 角标冷启动后应显示已上传而非一直同步中（Slice 4a）。
  2. 播放统计与进度：播放一首至 75% 后次数 +1、统计排序刷新、切歌/重启后上次进度恢复、自然播完停在末尾且下次从头（Slice 4b）。
  3. 曲库页面冒烟：一级/二级列表、Tabs、多选管理、导入/同步入口正常（Slice 5 接口拆分应无感）。
  4. 系统选择器：4 个入口 + 列表/网格 + 二级页打开选择器期间列表仍正常（Slice 3 已复测通过，可抽查回归）。
  5. 中文注释：`viewmodel/PlayerViewModel.ets` 与 `viewmodel/controllers/PlaybackNavigator.ets` 注释显示正常、无 `�?`。

## 潜在缺陷修复（2026-12-15，已完成，自动验证通过）

基于只读排查确认的 9 项高优先级问题，按计划切片独立提交、独立验证（基线 `8a2c7a0`）：

- Slice 1（`43ef31d`）共享封面版本：
  - `pages/Index.ets`：`RootOverlayView` 传入 `coverVersion: this.coverVersionForUi()`，同路径换封面时播放页/歌词页共享 `CoverArt` 能触发版本刷新。
- Slice 2（`fd5ad54`）文件夹同步排序持久化：
  - `viewmodel/controllers/MusicFolderSyncController.ets`：`commitFolderSongs` 在 `applySort(false)` 后保存 `this.host.getSongs()`；清理与当前歌被移除后的 `resetPlaybackAfterCurrentRemoved` 同用排序后数组，避免重启顺序回退及首行时长/歌词错位。
- Slice 3（`e371644`）AudioService stop 竞态：
  - `service/AudioService.ets`：`stop()` 在投播 `await stopForPlayerStop()` 后、`destroyPlayer()` 前增加 token 校验，避免旧 stop 误销毁新 load 的播放器/fd。
- Slice 4（`4b1bfe3`）cloudOnly 切换旧流：
  - `viewmodel/PlayerViewModel.ets`：`playIndex` 的 `cloudOnly` 分支在下载前同步重置播放状态并调用 `audio.stop()`，下载成功后再正常 `playIndex`；失败时不再残留旧 NAS/本地音频。
- Slice 5（`93f7107`）UI 销毁后异步回调：
  - `pages/SettingsCloudController.ets`：新增 `disposed` 与 `showToastIfActive`；登录/退出/云同步开关/手动同步/强制上传在异步等待后抑制 host UI 写入、toast、busy 复位与 force 定时器；提前捕获 context，`bind()` 复位状态。
  - `pages/index/IndexWindowController.ets`：新增 `disposed`；`getLastWindow().then()` 发现已销毁不再挂键盘/尺寸监听或写安全区，`dispose()` 置位后保留原有解绑。
- Slice 6（`70ebc47`）云音频传输并发：
  - `viewmodel/controllers/CloudAudioController.ets`：上传/下载增加 `transferStarting` 单飞锁，在首个 await 前占用、所有路径 `finally` 释放；提前返回只释放锁，不清理其它任务状态；`recoverPendingUploads()` 在拿锁后执行。
- Slice 7（`097b060`）NAS 在线元数据：
  - `service/webdav/WebDavOnlineMetadataController.ets`：新增 `awaitPixelMapWithTimeout`，超时后迟到 PixelMap 自动释放；`loadCover`/`saveEmbeddedCover`/`searchCover` 在写封面与标签兜底前加代际校验；`pump()` finally 只在同代际删除 `runningIds`，避免旧任务误删新任务占位。
- Slice 8（`fefc0bc`）歌单待删队列：
  - `service/cloud/CloudPlaylistDeleteQueue.ets`：导出纯函数 `pendingIdsWithoutFlushed`；`flush()` 增加 `flushing` 单飞保护，提交后只移除本次处理 id，保留期间新入队删除。
  - 新增 `entry/src/test/CloudPlaylistDeleteQueue.test.ets`（3 用例）并注册到 `List.test.ets`。
- Slice 9（`22cad24`）云同步变更保留：
  - `service/cloud/CloudChangeWatcher.ets`：泛型化 `CloudChangeWatcher<TContext>`，注入 `TimerScheduler`，新增公开 `onTablesChanged`；同步中先保留待拉取表并重排 timer，仅在真正 `autoPull` 前清空；“禁止尾随”抑制窗口继续丢弃 cloud-first 自身回声；`dispose()` 清理 timer 与 pending。
  - `service/CloudSyncService.ets`：字段改为 `CloudChangeWatcher<common.UIAbilityContext>` 并显式泛型构造。
  - 新增 `entry/src/test/CloudChangeWatcher.test.ets`（3 用例）并注册到 `List.test.ets`。

### 自动验证（最终）

- `scripts/gate.ps1`：exit 0。
  - `devecocli check arkts`：416 files，0 errors。
  - `devecocli check lint --incremental`：0 defects（干净工作区 0 files）。
  - `devecocli build`：BUILD SUCCESSFUL（exitCode=0）。
  - encoding：506 files，0 U+FFFD；invalidation：416 files，0 violation。
  - schema：8 tables aligned；silent catch：93 marked / 0 unmarked；V1/V2：416 files，0 violation。
- 全量单测：550/550（`Tests run: 550, Failure: 0, Error: 0, Pass: 550, Ignore: 0`），`hvigorw ... test` exit 0（原 544 + 新增 6）。
- 全量 lint（`devecocli check lint --format json`）：Issues 27，Errors 0，Warnings 21，Suggestions 6，Files checked 15（与质量收口基线一致）。
- 工作区：除未跟踪 `.ai/evidence/`（历史截图，按约定不提交）外无未提交改动。
- 提交链（本轮）：`8a2c7a0`（基线）→ `43ef31d` → `fd5ad54` → `e371644` → `4b1bfe3` → `93f7107` → `70ebc47` → `097b060` → `fefc0bc` → `22cad24`。

### 待人工验收（≤5 条）

1. 播放切换：NAS 在线播放中点击仅云端歌曲（可模拟下载失败/慢），旧 NAS 音频应立即停止且界面不再显示播放中，下载成功后正常播放；投播中停止/删除当前歌曲后立即切新歌，新歌不被误停。
2. 曲库/封面：按标题/添加时间排序 → 文件夹同步新增歌曲 → 重启，排序保持一致；当前歌被移除后首行高亮、时长、歌词一致；替换同路径封面后播放页/歌词页共享封面随版本更新。
3. UI 生命周期：设置页手动同步/登录/强制上传中关闭面板再打开，无迟到 toast/状态异常；Index 快速销毁重建后键盘高度与窗口尺寸监听不重复。
4. 云传输/同步：开启仅 Wi-Fi 后连续快速触发上传/下载，第二个操作提示忙碌且任务状态不串；待删队列 flush 期间删除的歌单重启后不被拉回；设备 B 在设备 A 同步中修改数据，A 本轮结束能自动补拉且不形成循环。
5. NAS 元数据：快速切换/刷新 NAS 目录或封面请求超时后，无旧封面写入与内存持续增长，后续歌曲元数据/封面仍能补全。

未做项：排查报告中「中低优先级（待进一步确认或复现）」的 4 项不在本轮修复范围；本次未做 UI 自动验证，以上 5 条待人工验收。

## 中低优先级缺陷修复（2026-12-15，已完成，自动验证通过）

继续修复排查报告中剩余 4 项「中低优先级（待进一步确认或复现）」问题，独立提交、独立验证（基线 `cbe4f7c`）：

- Slice 10（`3312c6b`）标签切换封面暂停定时器：
  - `pages/index/IndexTabsController.ets`：新增 `coverPauseTimer` 与 `pauseCoverRestoreBriefly()`；快速连续切标签时重置 350ms 定时器；`dispose()` 清理定时器并在自己持有暂停时恢复 `setCoverRestorePaused(false)`，避免定时器重叠或页面退出后仍修改共享 ViewModel。
- Slice 11（`dd14ae3`）云同步中止 `stopCloudSync` 竞态：
  - `service/CloudSyncService.ets`：`abortStaleSync()` 记录底层 `stopCloudSync()` 的 Promise（带序号避免旧 Promise 清理新状态）为 `abortStopPromise`；新增 `awaitPendingAbortStop()`；`syncNow()`/`syncSongFilesNow()` 在新同步置 `syncing=true` 前等待、等待后二次检查并发；`waitForIdleForMutation()` 在恢复判定后也等待中止完成，避免迟到的 stop 误中止新同步。
- Slice 12（`a901aad`）另存为歌词搜索隔离：
  - `viewmodel/controllers/LyricsOnlineSearch.ets`：新增独立 `saveService: LyricsService = new LyricsService()` 与 `searchLyricsForSave()`/`cancelSaveSearch()`；主检索与另存为检索共享 `searchWithService()` 逻辑但使用独立 generation/requests，互不取消。
  - `viewmodel/controllers/LyricsController.ets`：`ensureLyricsForSave()` 改用 `searchLyricsForSave()`；`resetForCacheClear()` 同时取消另存为检索；新增 `release()` 释放主/另存为检索。
  - `viewmodel/PlayerViewModel.ets`：`doRelease()` 改调 `this.lyrics.release()`。
- Slice 13（`e32d753`）导入超时/会话复位残留：
  - `common/AsyncTimeout.ets`：超时错误标记 `name='TimeoutError'` 并导出 `isTimeoutError(error)`，调用方可区分超时（底层任务可能仍在继续）与普通失败。
  - `viewmodel/controllers/ImportController.ets`：新增 `ImportAttemptResult` 与 `awaitImportAttempt()`；超时后不启动同 `songId` 的直连回退，并为迟到完成的导入结果挂清理；新增 `discardUnpublishedSong(songs)` 通过 `SongLibraryStore.deleteSong()` 清理未发布音频副本/封面/歌词缓存；`added` 提前声明并在 finally 中按 `publishedToLibrary` 清理未发布结果；当前歌导入后检测到会话失效时先丢弃当前结果再返回。
  - 新增 `entry/src/test/AsyncTimeout.test.ets`（2 用例）并注册到 `List.test.ets`。

### 自动验证（最终）

- `scripts/gate.ps1`：exit 0。
  - `devecocli check arkts`：416 files，0 errors。
  - `devecocli check lint --incremental`：0 defects（干净工作区 0 files）。
  - `devecocli build`：BUILD SUCCESSFUL（exitCode=0）。
  - encoding：507 files，0 U+FFFD；invalidation：416 files，0 violation。
  - schema：8 tables aligned；silent catch：93 marked / 0 unmarked；V1/V2：416 files，0 violation。
- 全量单测：552/552（`Tests run: 552, Failure: 0, Error: 0, Pass: 552, Ignore: 0`），`hvigorw ... test` exit 0（原 550 + AsyncTimeout 2）。
- 全量 lint（`devecocli check lint --format json`）：Issues 27，Errors 0，Warnings 21，Suggestions 6，Files checked 15（与质量收口基线一致）。
- 工作区：除未跟踪 `.ai/evidence/`（历史截图，不提交）外无未提交改动。
- 本轮提交链：`cbe4f7c`（基线）→ `3312c6b` → `dd14ae3` → `a901aad` → `e32d753`。

### 待人工验收（≤5 条）

1. 标签切换：快速连续切换多个分类标签后后台封面恢复不会被前一个定时器提前解除；离开 Index 页面时暂停状态恢复，重建后封面恢复仍正常。
2. 云同步恢复：模拟同步卡死/回前台/手动同步，旧同步被中止后新一轮同步能正常完成、不被迟到 `stopCloudSync` 误中止；开关禁用/启用正常。
3. 歌词另存为：当前歌曲歌词仍在加载时为当前或另一首歌执行另存为，当前歌曲歌词最终仍能正常显示，另存为歌词正常写入缓存；清缓存/退出时请求被取消。
4. 导入超时/中止：大文件导入超时后不复用同一 `songId` 启动回退双写；超时迟到完成或看门狗/会话复位后不残留未发布音频/封面/歌词文件，已发布歌曲不受影响，正常导入仍成功。
5. 回归抽查：上一轮 9 项高优先级修复的播放切换、曲库排序/封面、设置页销毁、云传输/同步、NAS 元数据场景仍正常。

## 模拟器验证（Pura X，本地 + WebDAV，2026-12-15，自动验证通过）

- 设备：Pura X（`127.0.0.1:5555`，API 26 Release，emulator）。覆盖安装保留既有 8 首曲库；未卸载/清数据/改签名/改系统设置；未改源码。
- 环境：本地音频位于 Download（用户已导入 8 首）；专用同步目录 `Download/NightSeaSyncTest`（用户放入 4 首）；WebDAV 使用用户提供的连接并保存为 `PuraX-Test`（凭据未落盘/未入提交/证据无密码明文）；通知权限已开通。
- 基线：`scripts/gate.ps1` exit 0（`check arkts` 416 files 0 errors；lint incremental 0 defects；build success；encoding 507 files 0 U+FFFD；invalidation 416/0；schema 8；silent catch 93/0；V1/V2 416/0）。`devecocli run --device 127.0.0.1:5555 --module entry` 安装启动成功，曲库 8 首保留。
- 证据目录：`.ai/evidence/emulator-verify-purax-20261215/`（未跟踪，不提交；约 135 个文件：`.png` 截图、`*.json` 关键 layout、`logs-*.txt` 日志）。

### 逐项结果

- **本地基础冒烟：pass**。8 首歌曲列表/封面显示；播放「新疆名歌」→ 暂停（进度保持 21375ms 不前进）→ 恢复 → 下一首「めぐる季節」→ 歌词页滑入（netease 定时歌词）→ 拖动进度 2:43→2:47 正常前进；返回曲库；强制停止重启后 8 首仍在。日志仅系统 AVSession 图像空 URI 提示；无应用级 ERROR/CRASH。
- **Slice 2 文件夹同步排序持久化：pass**。FOLDER 选择器选中 `NightSeaSyncTest`（4 首）后提示「音乐库已同步：新增 4 首」，曲库 12 首；设排序「名称」升序，顺序 Baby/Burning/Counting/Donde/Mustang/my long…。向专用目录加入新内容 `Bohemian Rhapsody - Queen.flac` 与重复内容 `CopyTest.flac`；同步后目录 5 首（重复内容按指纹跳过），曲库 13 首，Bohemian 插入名称升序正确位置，排序字段/方向保持；重启后 13 首顺序不变。移除专用目录中 Bohemian 副本（仅删该测试副本，Download 原文件保留）并同步：目录 4 首、曲库 12 首、Bohemian 消失；当前歌从被删的 Bohemian 自动切到同位置下一可见歌曲 Burning（第二遍 `removeSongsForFolderSync` 逻辑），截图确认 Burning 行绿色高亮+播放角标、迷你播放器/播放页标题 Burning、时长 4:02、歌词为 Burning 的 netease 命中结果；重启后仍 12 首且排序保持。
- **WebDAV / NAS 正常链路：pass（超时分支 limited）**。经导入菜单保存连接 `PuraX-Test`；测试连接成功（首次因输入把密码追加进用户名得到 401，修正后无错误；证据未记录凭据）。NAS 标签页出现（tab 栏横向滚动可见）；唯一连接自动进入根目录：文件夹 Music（hello.wav、second-tone.wav）与两首音频 `854932846_da2-1-192.mp3`、`Star Sky - Two Steps From Hell,Thomas Bergersen.flac`。FLAC 经系统元数据失败后走 tag fallback 成功（title/artist/album/duration 330579/cover=1）；刷新后行内显示 Star Sky / Two Steps From Hell/Thomas Bergersen - Battlecry 与内嵌封面；快速进出 Music/返回/下拉刷新/连续选歌后最终根目录元数据与封面正确、无旧任务覆盖；后续 mp3/Star Sky 元数据与封面均可补全（mp3 无标签保持文件名/未知歌手）。在线播放 Star Sky：`Audio state=initialized→prepared→playing`，进度前进，内嵌封面 artwork ready 并写播控元数据；歌词后续 netease 命中。下载并导入 Star Sky：`Import file 1/1 done added=1`、`RDB saveSongs: 13 rows`、`batch done elapsed=314ms`，本地曲库 13 首且迷你播放器可继续播放；再导入根目录 mp3：`RDB saveSongs: 14 rows`、`batch done elapsed=165ms`。
  - 观察（未修复，待评估）：首次进入/从 Music 返回根目录后，FLAC 元数据解析成功但列表标题/封面未即时回显，下拉刷新后立即显示正确；`onMetadata`/`notifyNasMetadataRow` 在 NAS 根连接路径的即时行刷新时序建议后续排查。快速切换后的最终正确性与无陈旧写入仍通过。
  - 超时分支（8s/15s/20s）未制造服务端延迟，未复现；依据 Slice 7 代码与 gate。
- **Slice 1 共享封面版本：limited**。曲库行/迷你播放器/播放页/歌词页封面显示正常（Star Sky 内嵌封面、Burning 等），但本地数据无可替换同路径封面的触发条件，未复现同路径封面更新后的 `coverVersion` 刷新；依据代码检查。
- **Slice 10 快速切标签/销毁：pass（精确重叠竞态 limited）**。hdc 快速点击（约 100ms 间隔）在 歌曲/歌单/文件夹/歌手/专辑 间切换 10 次后停止：曲库 14 首正常、界面响应、无崩溃/ERROR；再次快速切换后立即强制停止并重启，曲库 14 首恢复，文件夹页显示 NightSeaSyncTest 4 首/音乐 10 首，切标签正常。精确 350ms 定时器重叠需云端封面恢复队列触发，本地未复现，依据代码检查。
- **Slice 12 歌词另存为隔离：pass**。
  - 有歌词路径：Mustang cabriolet 行菜单「另存为」→ 系统保存面板显示「将 2 项文件保存至 NightSeaSyncTest」→ 确认返回 2 个 URI，`Save save picker returned 2 uri(s)`（音频 + `.lrc`）。
  - 真并发路径：选中无标签本地曲目 `854932846_da2-1-192`（由 NAS 下载导入），用搜索过滤至首行后以 `hdc shell uitest uiInput click` 快速执行 播放→更多→另存为。日志显示主歌词检索与另存为独立检索并发交错：主检索 `netease miss / qq no result` 约 00:27:25.1，另存检索 00:27:26.2 开始并同样走 netease/qq/lrclib；另存检索结束后打开保存面板（「将文件保存至 NightSeaSyncTest」，仅音频），主检索仍在 00:27:26.890 正常收尾 `854932846_da2-1-192: miss, networkFailed=false`，未被取消。确认保存返回 1 个 URI（音频）。`ensureLyricsForSave` 独立 `saveService` 隔离验证通过。
- **Slice 13 导入正常/超时：正常 pass，超时 limited**。正常导入路径通过文件夹同步新增（Bohemian 1 首）、重复内容去重跳过、NAS 下载导入（Star Sky、mp3）及连续多次导入；`Import batch done` 正常、门闩连续可用。120s/180s 超时路径未准备超大慢速文件，未在模拟器复现；依据 `AsyncTimeout.test`（2 用例）与 552 全量单测。
- **Slice 5 设置/窗口生命周期本地冒烟：pass**。打开设置 Sheet → 滚动至存储区 → 打开「音乐文件夹」子面板并返回 → 打开「NAS连接管理」子面板并返回 → 关闭设置回到曲库；搜索输入唤起键盘后系统返回键收起键盘；旋转屏幕到 2120x1320 横屏再恢复 1320x2120 竖屏，曲库 14 首与迷你播放器保持正常；无崩溃/重复监听/迟到状态。华为账号登录/同步销毁异步路径无法验证（账号不可用）。
- **歌单与基础页面**：切到歌单 Tab 显示 我的收藏 0 首 / 新建歌单，切回歌曲正常；无异常。
- **未验证（not_verified）**：Slice 3 投播停止竞态（无投播设备）；Slice 4 云端 only 切歌；Slice 6 云传输单飞；Slice 7 超时分支；Slice 8 云歌单待删队列；Slice 9 云变更监听；Slice 11 云同步中止等待；Slice 5 云端异步销毁部分；多设备同步。原因：模拟器无法登录华为账号/无投播设备/单模拟器。已有 gate 与 552 单测覆盖作为依据。

### 日志与收尾

- 最终 `devecocli log --level E --bundle-name com.mkdir800.nightsea` 无输出；`--crash` 返回 `No crash logs found for bundle 'com.mkdir800.nightsea'`。过程日志中的 `AVSession` / `AVMetadataHelper` 等 E 行为系统侧提示（无封面/元数据格式不支持），不属于应用崩溃/异常。
- 模拟器保持运行，应用停在歌曲曲库页（14 首，当前本地曲目 `854932846_da2-1-192`）；Download 原文件未删除，只增删了 `NightSeaSyncTest` 内测试副本及保存的测试副本（后续可由用户清理）。
- 本次无源码改动；仅文档记录与 `.ai/lessons.md` 更新。

## 修复：NAS 元数据行即时回显（2026-12-16，已完成，自动验证通过）

### 根因（代码路径 + 模拟器证据）

- `WebDavOnlineMetadataController.load()` 在 FLAC tag fallback + 封面保存成功后调用 `host.onMetadata`，`IndexBrowseController.onMetadata()` 中 `NasLibraryAdapter.applyMetadata()` 实际已原地更新 `songById` 的 `Song` 字段并写入 `metadataCache`（证据：同路径下拉刷新不再触发 tag fallback，仅重建 `Song` 对象回填即显示正确）。
- UI 不刷新：`Song` 是普通类（无 `@ObservedV2/@Trace`）；`CategoryDetailView` 的 LazyForEach key `${mode}-${song.id}-${index}-${languageVersion}-${layoutEpoch}` 与 `Song` 引用均不变；行由 `@Builder SongItem(song)` 按值传对象生成，`SongEntryView` 的 `title/artist/album/coverPath` 参数闭包不读取任何随元数据变化的 @Trace 状态，`notifyRange(index,index)`→`onDataChange(index)` 不会重新求值重渲染。置脏 300ms 校正路径的 `setItemsIfChanged` 也因元素引用相同返回 `false`，随后 `notifyRange` 同样无效；只有下拉刷新/切换目录触发 `setItems`→`onDataReloaded` 才重建行。

### 实现（`2cb65d3`）

- `viewmodel/LibraryViewState.ets`：新增 `@Trace nasMetadataRevision: number = 0`（NAS 元数据回写版本）。
- `pages/index/IndexBrowseController.ets`：`onMetadata` 在 `nasAdapter.applyMetadata(...)` 成功后自增 `this.state.nasMetadataRevision`；保留 `notifyNasMetadataRow` 与 300ms 校正路径（数据源持有旧对象时仍由 `setItems` 替换）。
- `pages/index/components/LibraryPageView.ets`：向 `CategoryDetailView` 传 `contentRevision: mode === LibraryView.NAS ? this.state.nasMetadataRevision : 0`。
- `pages/index/components/CategoryDetailView.ets` / `SongEntryView.ets`：新增 `@Param contentRevision`；在 `SongItem(song)` 的 `SongEntryView({...})` 参数中传入，使版本变化时参数更新闭包重新读取同一 `Song` 引用的最新 `title/artist/album/coverPath`，仅变化参数触发目标行局部重渲染；LazyForEach key、顺序、滚动位置与对象身份保持不变。

### 自动验证与模拟器复验

- `scripts/gate.ps1`：exit 0（`check arkts` 416 files 0 errors；lint incremental Errors 0；build BUILD SUCCESSFUL；encoding 507 files 0 U+FFFD；invalidation 416/0；schema 8 aligned；silent catch 93 marked / 0 unmarked；V1/V2 416/0）。
- 单测：552/552（Tests run: 552, Failure: 0, Error: 0）。
- Pura X（`127.0.0.1:5555`，保留既有数据与 `PuraX-Test` 连接）覆盖安装实测：
  - 重启后切入 NAS 标签，根目录 FLAC tag fallback 成功（`00:47:23.316 tag fallback ext=flac found=true ... cover=1`），不做下拉刷新，layout/截图立即显示 `Star Sky` / `Two Steps From Hell/Thomas Bergersen - Battlecry` 及内嵌封面；`854932846_da2-1-192.mp3` 行保持文件名/未知歌手。
  - 进入 `Music` 后系统返回根目录（metadataCache 清空重取，`00:47:55.700` 再次 tag fallback），不刷新立即显示正确元数据；行顺序不跳动。
  - `devecocli log --level E --bundle-name com.mkdir800.nightsea --from 2m` 无应用级 E 日志；`--crash` 无崩溃记录。
- 证据目录：`.ai/evidence/nas-metadata-immediate-refresh-20261216/`（未跟踪，不提交：截图、layout JSON、tag fallback 日志）。

## 新增功能：上传到 NAS（2026-12-16，已完成 `f879f30`）

### 实现

- `service/webdav/WebDavUploadRules.ets`：纯规则 `isNasUploadableSong` / `filterNasUploadableSongs` / `filterNasUploadableIds`、`webDavSafeUploadName` / `webDavUploadSourceName`（沙箱 `<songId>.<ext>` 时优先原始 sourcePath 文件名）、`uniqueWebDavUploadName`（大小写不敏感，扩展名前追加 ` (1)` 序号）、`webDavUploadContentType`、`joinWebDavRemotePath`、`isValidWebDavFolderName`；新增 `entry/src/test/WebDavUploadRules.test.ets` 6 条并注册 `List.test.ets`。
- `service/webdav/WebDavClient.ets`：新增原始 `put(remotePath, ArrayBuffer, contentType, onProgress, isCancelled)`（HTTP PUT + `extraData` 二进制、`dataSendProgress`、读超时 120s、自签名 `remoteValidation:'skip'`、关闭时 destroy 中止）与 `createDirectory(remotePath)`（POST + `customMethod:'MKCOL'`，200/201 成功、405 已存在返回 false）。
- `service/webdav/WebDavUploadService.ets`：`WebDavUploadRequest/Result` + 顺序上传；逐首通过 `SongSourceService.ensureAccess/openReadOnly` + `fileIo` 读入完整 `ArrayBuffer`，上传后释放；支持进度回调、单首失败继续、取消标记与取消位置；不触碰 UI 状态。
- `service/webdav/WebDavUploadController.ets`（`@ObservedV2`）：连接列表 → 目录浏览（仅文件夹）→ 新建文件夹（MKCOL 后进入）→ 上传进度/取消；代际 `session/connectToken` 防迟到结果；后台任务 `retain/releaseOnDemandTransfer`；`handleBack` 目录/连接层级返回；`dispose` 中止请求并释放资源。
- 弹层与入口：
  - `SheetKind.NAS_UPLOAD = 17`；`SheetSession.uploadSongIds`（关闭其他面板转打开时保留，`closedKind===NAS_UPLOAD` 时清空）；`IndexSheetPresenter` LARGE 高度与返回回调 `handleNasUploadBack`。
  - 新增 `pages/index/sheets/webdav/NasUploadSheet.ets`（连接列表、目录浏览、新建文件夹内联表单+键盘 inset、底部目标与上传按钮、进度条与取消）；`SheetHostView` 分支与参数；中英文 `nas_upload_*` 资源。
  - 单首：`SongActionSheet` 本地歌曲「上传到 NAS」+ `SongActionController.uploadNas()`。
  - 批量：`ManageBar` 增加「上传NAS」（本地可上传数量为 0 时置灰）、`SelectionActionController.uploadNas()`、`LibraryPageView` 新增 `nasUploadAvailable`/计数与回调。
  - `IndexAssembly` 持有 `nasUpload` 控制器与宿主：`nasUploadAvailable()`、`openNasUpload()`、`onUploadFinished`（Toast 汇总、关闭面板、若停留在目标目录则 `IndexBrowseController.onNasUploadFinished()` 刷新）。
- 已知限制/说明：`@ohos.net.http` 无流式原始 PUT 请求体，上传需整首读入 `ArrayBuffer`（每次仅一首，超大文件有内存峰值）；取消为尽力中止，服务端可能已提交正在发送中的完整文件；不自动上传 `.lrc`/封面；不上传 `onlineOnly`/`cloudOnly`；请求失败/不支持的 MKCOL/PUT 走既有错误分类 Toast。

### 自动验证

- `scripts/gate.ps1`：exit 0（`check arkts` 420 files 0 errors；lint incremental Errors 0；build BUILD SUCCESSFUL；encoding 512 files 0 U+FFFD；invalidation 420/0；schema 8 aligned；silent catch 96 marked / 0 unmarked；V1/V2 420/0）。
- 全量单测：558/558（Tests run: 558, Failure: 0, Error: 0；原 552 + `WebDavUploadRules` 6）。
- Pura X 模拟器（`127.0.0.1:5555`，保留既有数据；登录框/连接凭据未写入证据）：
  - 单首：歌曲行「更多」出现「上传到 NAS」；面板列出 `PuraX-Test`，连接后进入根目录；「新建文件夹」输入 `NightSeaUploadTest` 后 MKCOL 成功并进入新目录；上传 1 首（Baby, I Love You）完成后自动关闭并回到曲库，NAS 根出现 `NightSeaUploadTest`，目录内显示解析后的标题/歌手（`Baby, I Love You (LP版)` / `Ramones - End of the Century`）。
  - 自动重命名：重复上传同一首到同目录后该目录出现 2 条同名行（未覆盖，生成唯一远端名）；再次批量上传后为 3 条 Baby + 1 条 Burning，证明批内/跨批均重命名。
  - 批量：多选管理栏显示「收藏/加入歌单/上传NAS/屏蔽/删除」无重叠；选择 2 首后点「上传NAS」→ 目标确认按钮显示「上传 2 首到此处」，上传中布局显示「正在上传 2/2」「50%」「取消上传」。
  - 取消：批量上传瞬间点「取消上传」→ Toast「已取消上传」、面板关闭；服务端可能保留已在途的完整文件（目录由 4 项变为 5 项），无崩溃；返回/再次打开正常。
  - 返回层级：面板内从子目录系统返回到根目录、再返回到连接列表、再返回关闭面板均正常。
  - 日志：`devecocli log --level E --bundle-name com.mkdir800.nightsea` 无应用级 NightSea 异常（仅系统组件提示）；`--crash` 无崩溃记录。
- 证据目录：`.ai/evidence/nas-upload-20261216/`（未跟踪，不提交：关键 layout JSON 与日志）。
- 模拟器远端 `PuraX-Test` 根目录留下测试目录 `NightSeaUploadTest`（内含 5 个测试音频文件），待用户按需清理。

## 管理栏合并上传按钮与目标菜单（2026-12-16）

### 实现

- 新增 `common/library/ManageUploadRules.ets`：`ManageUploadAction { NONE, DIRECT_CLOUD, DIRECT_NAS, OPEN_MENU }` 与纯函数 `resolveManageUploadAction(cloudAvailable, cloudUploadableCount, nasAvailable, nasUploadableCount)`；两个目标都已配置时返回 `OPEN_MENU`（即使某一项目前可上传数量为 0，菜单中该项置灰），仅一个目标配置且可用时直达，均不可用返回 `NONE`；新增 `entry/src/test/ManageUploadRules.test.ets` 4 条并注册 `List.test.ets`。
- `components/library/ManageBar.ets`：原「上传云端」「上传NAS」两个操作项合并为单个「上传」按钮（图标 `upload`、文案 `manage_upload_short`），点击由 `resolveManageUploadAction` 决定：直达云端 / 直达 NAS / 打开菜单；菜单使用与播放页「更多」一致的 `bindPopup`（`Placement.Top`、`enableArrow:false`、`autoCancel:true`、`mask:true`、`popupColor: Theme.CARD_SOLID`、`backgroundBlurStyle: BlurStyle.NONE`、`radius: Theme.R_CARD`、`shadow: ShadowStyle.OUTER_DEFAULT_MD`、`targetSpace: 8`），内容为横向图标按钮（44×44、图标 22vp、间距 4、padding 6）：云端 `cloud-arrow-up`（新文案 `cloud_audio_upload_to_cloud` 上传到云端/Upload to cloud）、NAS `externaldrive-3`（复用 `nas_upload_song`）；不可用项降透明度并阻止点击；`@Local uploadMenuVisible` + `@Monitor` 在选中数量/可上传数量/可用性变化时关闭菜单，`aboutToDisappear` 复位；菜单项使用无参 `@Builder` 直接读取组件状态，避免 `@Builder` 按值参数不刷新。
- i18n：`base`/`en_US` 新增 `manage_upload_short`（上传/Upload）、`cloud_audio_upload_to_cloud`（上传到云端/Upload to cloud）；保留 `nas_upload_short` 与 `cloud_audio_upload_short` 资源不删。

### 自动验证

- `scripts/gate.ps1`：exit 0（`check arkts` 421 files 0 errors；lint incremental Errors 0；build BUILD SUCCESSFUL；encoding 514 files 0 U+FFFD；invalidation 421/0；schema 8 aligned；silent catch 96 marked / 0 unmarked；V1/V2 421/0）。
- 全量单测：562/562（Tests run: 562, Failure: 0, Error: 0, Pass: 562, Ignore: 0；原 558 + `ManageUploadRules` 4），`hvigorw ... test` exit 0（运行前需设 `DEVECO_SDK_HOME`）。
- 模拟器/真机 UI 验证未执行（按用户此前偏好取消测试；且模拟器无法登录华为账号，`cloudUploadAvailable=false`，双目标弹出菜单需真机人工验收；仅 NAS 场景与单按钮布局待验收）。

## 随机播放逻辑修复（2026-12-16）

### 实现

- 队列随机：`PlaybackQueue` 新增 `invalidateShuffle()` 清空 `shuffleOrder`/`shuffleVersion`，在 `setIds`、`clear`、`clearByUser` 时调用，重播同一歌单或重建队列必定重新洗牌；`PlaybackPreferencesController.setPlayMode(SHUFFLE)` 在重建曲库随机顺序的同时，经新增的 `PlaybackPreferencesHost.invalidateQueueShuffle` → `PlaybackHostContext` → `PlaybackHosts` → `PlayerViewModel` 调用 `queue.invalidateShuffle()`，切回随机模式重新生成队列随机顺序（曲库增删/排序仍只重建曲库随机顺序）。
- 曲库随机边界：`LibraryShuffle.stepIndex` 在 `currentIndex < 0` 时按 `start = step >= 0 ? -1 : 0` 起步，与 `peekIndex` 对齐，修复无当前曲时 `step=-1` 跳过随机排列末项及 rebuild 分支偏移。
- 在线（NAS）随机：`OnlinePlaybackQueue` 新增洗牌袋 `shuffleOrder`（song id 列表）+ `shuffleDirty`，`setSongs`/`clear`/`remove` 失效；`shuffleTarget(step)` 以当前曲 id（含 detached 曲）定位游标，按 `step` 环绕并跳过当前曲（单曲队列返回自身）；`peek(SHUFFLE)` 直接复用该计算，`next(SHUFFLE)`/`previous(SHUFFLE)` 基于同一随机排列步进并更新 `index`/清理 detached；删除 `randomOther()`。一轮洗牌内不重复，`previous` 回到实际上一首，预览与实际切歌一致；移除当前曲会重新洗牌（与本地队列一致）。

### 自动验证

- `scripts/gate.ps1`：exit 0（`check arkts` 421 files 0 errors；lint incremental Errors 0；build BUILD SUCCESSFUL；encoding 514 files 0 U+FFFD；invalidation 421/0；schema 8 aligned；silent catch 96 marked / 0 unmarked；V1/V2 421/0）。
- 全量单测：568/568（Tests run: 568, Failure: 0, Error: 0, Pass: 568, Ignore: 0；原 562 + 6），`hvigorw ... test` exit 0。
- 新增用例：`PlaybackQueue` 1 条（`setIds`/`invalidateShuffle`/`clear`/`clearByUser` 使随机缓存失效）；`LibraryShuffle` 1 条（无当前曲时 `stepIndex(±1)` 与 `peekIndex(±1)` 一致）；`OnlinePlayback` 4 条（随机预览与 next/previous 一致且 previous 回到原曲；一轮遍历不重复且回起点；首尾边界预览回绕；单曲队列重复自身）；`PlaybackPreferencesController` 补充队列随机失效计数（仅切入 SHUFFLE 时 +1）。
- 模拟器/真机 UI 未执行（纯导航逻辑修复，以单测覆盖）。

## 随机播放随机起始歌曲（2026-12-16）

### 实现

- `LibraryShuffle.ets` 导出 `pickShuffleStartIndex(playable, roll)`：以随机起点在 `[0, total)` 循环扫描并返回首个可播歌曲下标，空列表或全不可播返回 `-1`。
- 本地首次播放：`PlaybackNavigator.firstPlayIndex()` 在非随机模式返回 `0`（保持原行为），随机模式下：队列非空时用 `queue.nextShuffleId(1, '', getQueueSignature(), playable)` 取洗牌袋首个可播项下标；队列为空时对曲库构造 `!isBlocked && !cloudOnly` 可播数组并调用 `pickShuffleStartIndex`；`PlayerViewModel.toggle()` / `resume()` 的 `currentIndex < 0` 分支改用该下标，不再固定 `playIndex(0)`。
- 本地「全部播放」：`PlayerViewModel.playSongs(songs)` 在随机模式下对传入列表按 `indexOfId >= 0 && !blocked` 构造可播数组并随机取起始歌曲，其余模式仍从 `songs[0]` 开始；队列由 `applySongQueue` 设置并失效随机缓存，下一首按当前曲继续洗牌袋顺序。
- NAS 在线「全部播放」：`OnlinePlaybackController.playNasOnlineAll(songs)` 在随机模式下按 `song.onlineOnly` 可播数组随机选起始曲，其余模式从 `songs[0]` 开始；`PlayerViewModel.playNasOnlineAll` 转发，`IndexBrowseController.playDetailAll()` NAS 分支由 `playNasOnline(songs, songs[0].id)` 改为调用该方法。显式点选单曲（`playSongsFrom`/`playPlaylistSong`/`playSongById`/在线点选）保持不变。

### 自动验证

- `scripts/gate.ps1`：exit 0（`check arkts` 421 files 0 errors；lint incremental Errors 0；build BUILD SUCCESSFUL；encoding 514 files 0 U+FFFD；invalidation 421/0；schema 8 aligned；silent catch 96 marked / 0 unmarked；V1/V2 421/0）。
- 全量单测：573/573（Tests run: 573, Failure: 0, Error: 0, Pass: 573, Ignore: 0；原 568 + 5），`hvigorw ... test` exit 0。
- 新增用例：`LibraryShuffle` 1 条（`pickShuffleStartIndex` 固定 `roll` 的起点/回绕/边界/空与全不可播）；`PlaybackNavigator` 4 条（非随机返回 0；随机跳过 cloudOnly 首曲返回随机可播项；全不可播返回 -1；随机且队列非空时返回队列随机首个可播歌曲下标）。
- 模拟器/真机 UI 未执行（纯起始选择逻辑，由单测覆盖）。

## 审计：性能、冗余与复用（2026-12-16）

- 新增 `docs/performance-redundancy-audit.md`：基于 `master @ c96abdd` 的静态代码审查，记录运行效率问题（P-1～P-17：滚动/渲染期重复全库派生、歌单摘要按行重建、批量收藏/屏蔽 O(n²) 与逐首写库、云封面推送跳过判断过晚、统计/进度落盘放大、主线程同步 IO、排序比较器重复计算、拼音缓存全清抖动、歌词/列表渲染与 LazyForEach key 等）、冗余实现（R-1～R-11）、可复用模块/函数（U-1～U-8）、未使用/可收窄导出（D-1 8 个零调用 public 方法、D-2 候选）与后续 5 个实施切片。
- 性质：仅审计文档，不改业务代码；未做真机 Profiler/UI 测试。
- 自动验证：未运行 gate/单测/模拟器（无源码/资源变更）；文档编码与引用行号人工复核。

## 性能/冗余整改实施（2026-12-16）

### 已完成切片

- Slice 1（`8581c43`、Slice 1b、`277a3f2`）：抽取 `common/HashUtil.ets`（`fnv1aString/fnv1aBytes/formCardHash`）、`ArrayUtils.ets`（`shuffledCopy/sameArrayItems`）、`RemotePath.ets`、`AudioFormats.ets`，并统一 WebDAV 错误映射、端口/路径处理、音频扩展名/MIME、封面缓存键、UUID、`RdbUtils.runInTransaction`、`FileUtil.removeFileQuiet`、`Debouncer`；新增/扩展对应单测。
- Slice 2（`63797af`、`5a141a1`）：`SongRemovalMath.splitSongsByIds` 改 Set；新增 `PlaylistBatchRules`（`collectAddableSongIds/partitionSongIds`）与 `BlocklistBatchRules`（`collectNewBlockedIds`）；`PlaylistController` 批量成员读写与索引，`BlocklistController.blockSongs` 批量屏蔽一次处理队列/当前曲，`PlayerViewModel.likeSongs`/`SelectionActionController` 批量收藏/屏蔽。
- Slice 3（`26e44d7`、`0ac477f`、`d026473`）：滚动/字母索引直读 `groupSources/playlistsSource/detailSources`；新增 `LibraryGridLayout`、`rootGridLayout`、`RootRenderState` 与 `LibraryRootContent`；`PlayAllHeader` 改为 count/titleOnly 派生、`IndexListPresenter.playAllCountForView` 不构造歌单；新增 `PlaylistsViewItem`、`playlistSummary`；新增 `DetailViewData`/`detailSnapshot` 快照与 `CategoryDetailView` 单入口；新增 `BoundedStringCache`、`PinyinHelper.normalizeQuery/matchesNormalized`、`matchesSongQueryPrepared` 与查询预归一化。`PinyinHelper.raw` 兜底：转换结果为空时保留原文小写，避免部分环境空转换导致索引为空。
- Slice 4（`b441a21`、`ae70eb3`、`faa9191`）：`CoverMetadataStore` 来源 Map 索引；`CoverFileStore.cloudCoverPath`；`CloudCoverController` 按封面文件 size+mtime 缓存准备结果；`CoverController.refreshMissingCovers(includeMissed, trustExistingPaths)`，启动延迟任务 trusted；`PlayStatsController` 传递单曲 id；`CloudLibraryController.pushSongMetaForSong` 5 秒合并增量；`CloudUploadQueue`/`CloudSongMetaStore` 支持 `partial` 并新增 `mergeOwnedSongKeys`；`PlaybackProgressController` 去重写；`FormCardService` 文件戳缓存且写入同步更新缓存；`LyricsCacheStore` 内存索引 + 400ms 合并落盘 + `flushIndex()`，`CacheService.flush/flushSync` 触发落盘；`SongSorting` 预取统计值、歌单名比较预计算显示名。
- Slice 5（`875ca2b`、`edabf96`、`d351bc1`、`d24251e`、`2931108`）：歌词页 `LazyForEach` + `LyricLineView` 并移除 `currentLyricIndex` 传参；`CategoryDetailView`/`GroupSongsSheet`/`LyricsApplySheet` 稳定 key（封面变化用 `coverVersion` monitor reload）；`CoverArt` 缓存命中版本变化短路 + `CollectionRow/Card` 启用 `deferLoad`；新增 `MorphState`（`@ObservedV2`）与 `CoverMorphOverlay`，Index 不再读取 morph；收藏 id Set 版本索引、云下载 O(1) `AppUiState.isCloudAudioDownloading`、非当前行播放态短路；清理队列计数镜像、选择 revision、屏蔽名单/文件夹计数缓存（新增 `FolderSongCounts` 纯函数+单测）、NAS 上传目录缓存、云音频选择 Set 与按钮派生计数、WebDAV 连接 List 直出、`playFromList` 使用 `indexOfId`、`CoverController` Set/Map 与批量释放封面路径。

### 未完成 / 待人工

- Slice 5.7 部分完成：新增 `common/Dialog.ets`（`showConfirmDialog`）替换 15 处两按钮确认弹窗（3 按钮的移除文件夹弹窗保留原样）；新增 `common/FavoritePop.ets` 统一播放页/歌词页/歌曲行/歌曲卡片心形弹跳；`SongPickerEmptyState` 合并搜索空态分支；`NasUploadSheet` 两处空态改用 `EmptyStateView`。`SheetButtonRow`、`SheetTextField`、`WebDavConnectionRow` 未抽取（WebDAV 表单/登录框样式差异大，需人工视觉验收后单独实施）。
- 真机/人工验收待执行：桌面卡片歌词与快照、歌词缓存重启/清缓存、进度恢复、云封面/云元数据 partial 同步（模拟器无法登录华为账号）、各列表 tabs/二级页/滚动/字母/空态、歌词页长歌词/滚动/高亮/切歌/后台重建、morph 动画、收藏/下载状态、队列/屏蔽/文件夹/NAS 上传/云音频/WebDAV 列表、各确认弹窗与 Sheet 控件视觉。

### 自动验证基线

- 最终提交 `d24251e`（+ `2931108`）：`scripts/gate.ps1` exit 0（`check arkts` 435 files 0 errors；lint Errors 0；build BUILD SUCCESSFUL；encoding 537 files 0 U+FFFD；invalidation 435/0；schema 8 aligned；silent catch 86 marked / 0 unmarked；V1/V2 435/0）。
- 全量单测：613/613（原 573 + Slice 1 14 + Slice 2 10 + Slice 3 11 + Slice 4 3 + Slice 5 2），`hvigorw ... test` exit 0。

## 管理页上传目标半模态菜单（2026-12-16）

- 管理栏“上传”改为经 `SheetKind.UPLOAD_OPTIONS` 打开 `UploadTargetSheet`：标题“上传”，首行“上传到云端”（仅云同步可用时显示），其余行显示当前已保存 NAS 连接；云同步未启用且仅一个 NAS 连接时直接进入 NAS 上传面板并自动连接该连接。
- `ManageUploadRules` 移除 `DIRECT_CLOUD`：云同步未启用 + 单 NAS → `DIRECT_NAS`，其余可上传场景 → `OPEN_MENU`；`SelectionActionController.uploadNasToConnection` 传递目标连接，`NasUploadSheet.targetConnectionId` 在 `controller.open()` 后自动 `selectConnection`。
- `SheetSession` 保存上传菜单行可用状态与目标连接；`uploadTargetConnectionId` 按既有约定不在 `clearAfterDismiss` 中清空，仅 `NAS_UPLOAD` 关闭时清空，保证菜单关闭后排队重开 NAS 面板时目标连接不丢失。
- 自动验证：`scripts/gate.ps1` exit 0（438 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 540 0 U+FFFD；invalidation 438/0；schema 8 aligned；silent catch 86/0；V1/V2 438/0）；全量单测 614/614（`ManageUploadRules` 扩展为 5 条，`IndexSheetPresenter` 增加 `UPLOAD_OPTIONS` 高度断言）。
- 人工验收待执行：管理页进入上传菜单/隐藏云端行/单 NAS 直达自动连接/多 NAS 行选择自动连接/禁用态与无障碍视觉。

## 歌曲更多菜单上传入口合并（2026-12-16）

- 新增 `common/library/UploadTargetRules.ets`：`UploadTargetKind`（NONE/CLOUD/NAS/BOTH）、`resolveUploadTargetKind`、`uploadTargetIconName`；`ManageBar` 与 `SongActionSheet` 共用同一图标规则（云端 `cloud-arrow-up`、NAS `externaldrive-3`、两者/回退 `upload`）。
- `SongActionSheet` 将“上传”和“上传到 NAS”两行合并为单行：仅云端显示“上传到云端”，仅 NAS 显示“上传到 NAS”，两者皆可显示“上传”，都不可用隐藏；两者皆可时打开 `UPLOAD_OPTIONS` 上传目标菜单，`SheetSession.uploadMenuSongId` 区分歌曲来源与管理栏多选来源。
- `SongActionController.uploadNasToConnection` 与 `SongActionHost.openNasUpload(songIds, connectionId)` 支持单曲 NAS 上传带目标连接；目标菜单选云端走单曲云上传，选 NAS 连接关闭后排队重开 `NAS_UPLOAD` 自动连接。
- 自动验证：`scripts/gate.ps1` exit 0（439 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1V2 全通过）；全量单测 616/616（新增 `UploadTargetRules` 2 条）。
- 人工验收待执行：歌曲更多菜单四种上传目标分支的文本/图标/点击行为，以及两者皆可时目标菜单→云端/NAS 连接跳转。

## 播放页更多菜单上传入口合并（2026-12-16）

- `PlayerMenu` 将云端/NAS 两个上传图标合并为一个，复用 `UploadTargetRules`：仅云端 `cloud-arrow-up`（无障碍“上传到云端”），仅 NAS `externaldrive-3`（“上传到 NAS”），两者皆可 `upload`（“上传”并打开 `UPLOAD_OPTIONS` 目标菜单），都不可用或在线播放不显示。
- `PlayerTopBar`/`Index` 接线 `onMenuUploadMenu`，`IndexSheetRouter.uploadPlayerMenuTargets(cloudEnabled, nasEnabled)` 设置 `uploadMenuSongId = song.id` 并打开目标菜单；单曲回调复用既有 `SheetHostView` 分支（云端 `songActions.uploadCloud()`、NAS `uploadNasToConnection` 自动连接）。
- 自动验证：`scripts/gate.ps1` exit 0（439 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 616/616。

## 删除歌曲信息调试信息页面与入口（2026-12-16）

- 删除 `components/SongDebugDialog.ets` 与 `service/SongIdDebugService.ets`；`SongInfoSheet` 移除标题五连击入口（`onTitleTap`/计数/定时器/`debugController`）与 `contentHash` 参数；`SongInfoPresenter` 移除 `debugInfoText`/`schemeText`/`idFormatText`；`SheetHostView` 移除调试传参；`Timing.ets` 移除 `DEBUG_TAP_RESET_MS`；中英文字符串各移除 12 个调试键。
- 自动验证：`scripts/gate.ps1` exit 0（437 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 616/616；残留引用检索无命中。

## 字母索引槽常驻留白与滚动条（2026-12-16）

- 索引侧固定预留 `INDEX_BAR_RESERVED_WIDTH + SONG_ROW_INDEX_GAP = 41vp`，不再随字母索引显隐收缩；`GridMetrics` 移除 `hasIndex` 分支，根列表/详情/歌单选歌器列宽与页边距在索引显隐时保持不变。
- 新增 `ScrollIndicatorMath`（纯函数 + `@ObservedV2 IndexScrollIndicatorState`）与 `IndexSlotScrollBar`：隐藏字母索引时在同一槽位按 grip 侧显示可拖动滚动条（24vp 槽宽、4vp 滑块、最小 24vp）；`GridSurface`/`ListSurface` 上报可见范围，根列表、二级详情与 `PlaylistSongEditor` 接入；滚动回调只更新状态对象不触发父页面重建。
- 自动验证：`scripts/gate.ps1` exit 0（440 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 620/620（新增 `ScrollIndicatorMath` 4 条）。
- 人工验收待执行：索引显隐无跳动、搜索/短列表/空态留白、左右握持侧、滚动条滑块与拖动交互。

## 索引槽滚动条改为原生 ScrollBar（2026-12-16）

- 用 ArkUI 原生 `ScrollBar` 绑定列表 `Scroller` 重写 `IndexSlotScrollBar`（API 20 `scrollBarColor(ColorMetrics)`，失败回退中性色），移除自绘可见范围计算、`IndexScrollIndicatorState`、`GridSurface`/`ListSurface` 的滚动回调状态更新与拖动 `scrollToIndex` 步进；保留 41vp 索引槽常驻留白、grip 侧对齐与 `AlphabetIndexHost` 切换。
- 删除 `ScrollIndicatorMath.ets` 与其测试；清理 `LibraryGridLayout.columns`/`DetailViewData.columns`/`LibraryRootGrid.totalCount` 等仅服务自绘滚动条的字段与传参。
- 自动验证：`scripts/gate.ps1` exit 0（439 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 616/616。
- 人工验收待执行：原生 ScrollBar 在 24vp 槽内的默认滑块视觉宽度/位置、快速滑动与拖动跟手度、短列表不显示异常滑块、索引显隐与左右握持侧切换。

## 索引槽滚动条自动隐藏与主题绿（2026-12-16）

- `IndexSlotScrollBar` 的 `ScrollBar` 状态改为 `BarState.Auto`：滚动/拖动时显示绿色滑块，停止操作后由系统自动淡出；颜色使用 `Theme.ACCENT`（失败回退半透明绿色），41vp 槽位留白与其余逻辑不变。
- 自动验证：`scripts/gate.ps1` exit 0（439 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 616/616。
- 人工验收待执行：静止不显示滑块、滑动后出现并自动隐藏、拖动跟手与松开隐藏、绿色视觉与短列表表现。

## 歌曲更多菜单上传到 NAS 单连接自动进入（2026-12-16）

- `WebDavUploadRules` 新增纯函数 `resolveNasUploadConnectionId(requestedConnectionId, connectionIds)`：显式指定优先；未指定且恰好 1 个连接时返回该连接；其余返回空串。
- `NasUploadSheet.connectTargetIfNeeded` 在 `controller.open()` 同步加载连接后使用该函数，因此歌曲更多菜单仅 NAS 可直接进入唯一连接目录浏览，与“管理”页单连接行为一致；多连接仍显示连接列表，0 连接保持空态，显式目标菜单路径不变。
- 自动验证：`scripts/gate.ps1` exit 0（439 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 617/617（`WebDavUploadRules` 新增 1 条）。
- 人工验收待执行：单 NAS 连接歌曲更多“上传到 NAS”直接进入目录浏览、多连接显示列表、目标菜单选择连接正常、连接失败沿用现有错误提示、管理页回归。

## 管理栏上传图标按可用目标稳定显示（2026-12-16）

- `ManageBar.uploadIconName()` 改为按 `cloudUploadAvailable` 与 `nasConnectionCount > 0` 解析图标（仅云 `cloud-arrow-up`、仅 NAS `externaldrive-3`、两者 `upload`），不再依赖选中项可上传数量；进入管理态未选歌即显示正确图标，选中只影响置灰与点击后的可用状态。
- 自动验证：`scripts/gate.ps1` exit 0（439 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 617/617。
- 人工验收待执行：仅云端/仅 NAS/两者皆可在未选歌与选中/取消选中时图标稳定、禁用态与点击行为回归。

## 管理栏按钮置灰/恢复过渡动画（2026-12-16）

- `Icon` 新增可选 `colorAnimMs`（默认 0，其他页面图标仍瞬时切换），在 `SymbolGlyph.fontColor` 后应用隐式动画。
- `ManageBar` 各操作按钮的图标/文字颜色变化与外层透明度变化统一使用 `Theme.D_DISABLED`（200ms）+ `Theme.EASE` 隐式属性动画；屏蔽按钮补充与删除按钮一致的禁用透明度并参与过渡；点击守卫、无障碍描述、布局与启用判定保持不变。
- 自动验证：`scripts/gate.ps1` exit 0（439 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 617/617。
- 人工验收待执行：选中/取消选中、上传可用性变化、NAS 下载模式、连接/歌单管理删除按钮的置灰/恢复过渡，快速连续操作无残留；真机确认 SymbolGlyph 颜色过渡生效（若不生效回退为双 Icon 交叉淡入淡出）。

## 修复管理态搜索闪退并允许管理态搜索（2026-12-16）

- 根因：管理态搜索图标可点，`toggleSearch` 置 `showSearchBar=true`，但 `LibraryHeader` 仅在 `showSearchBar && !manageMode` 时渲染 `headerSearchInput`，120ms 后延迟 `requestFocus` 找不到输入框抛未捕获异常闪退。
- 修复：`LibraryHeader` 搜索栏渲染条件改为 `this.showSearchBar`（管理态也可展开搜索，不禁用搜索图标）；`IndexSearchSortController` 延迟聚焦回调先判 `showSearchBar`，并用 try/catch（silent-ok）容错快速关闭/切换竞态；`Index.onBackPress` 仍先关搜索再退管理。
- 自动验证：`scripts/gate.ps1` exit 0（439 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 617/617。
- 人工验收待执行：各页面管理态点击搜索图标展开/聚焦/筛选/取消不闪退、管理选择保留、系统返回先关搜索再退管理、普通搜索回归、搜索打开时进入管理保持搜索、快速取消/切页无无效聚焦。

## 未登录时隐藏设置页云同步相关设置（2026-12-16）

- `SettingsSections.ets` 的 `CloudSyncSection` 将账号行之后的所有云同步设置统一包入 `if (this.loggedIn)`：云同步总开关、手动同步、云音频仅 Wi-Fi、导入后自动上传、云端音频管理入口；未登录时卡片仅保留账号登录行，登录/登出后随 `account.isLoggedIn()` 即时显隐；登录后云同步关闭时的置灰逻辑保持不变。
- 自动验证：`scripts/gate.ps1` exit 0（439 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 617/617。
- 人工验收待执行：未登录仅显示账号登录行且无空白占位、登录后全部显示且置灰逻辑正常、登出后立即隐藏、单列/双栏布局回归。

## 单 NAS 连接上传根目录返回直接退出面板（2026-12-16）

- `WebDavUploadController.handleBack()` 在浏览态根目录且 `connections.length === 1` 时返回 `false`，由 `NasUploadSheet.onBack` 走 `onClose()` 直接关闭面板；多连接根目录仍 `backToConnections()` 回连接列表，子目录回上级与其他阶段行为不变。
- 新增 `entry/src/test/WebDavUploadBack.test.ets`（3 条：单连接根目录返回关闭、多连接根目录回连接列表、连接列表/上传中返回语义）并注册到 `List.test.ets`。
- 自动验证：`scripts/gate.ps1` exit 0（439 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 620/620。
- 人工验收待执行：单连接自动进入根目录返回直接关闭、子目录逐级返回后根目录返回关闭；多连接根目录返回连接列表；关闭后重开可自动重新连接。

## 收拢上传逻辑到共享 UploadActionController（2026-12-16）

- 新增 `pages/index/UploadActionController.ets`：统一管理栏多选、歌曲更多菜单、播放页菜单的云上传/NAS 上传前置过滤（`filterLocalOnlyUploadable` / `filterNasUploadableIdsByLookup`）、来源收尾（单曲关闭动作面板、多选退出选择）、空集合/结果/异常 toast、`openNasUpload` 调用，以及目标菜单按 `uploadMenuSongId` 空/非空分流。
- `WebDavUploadRules` 新增按 ID 顺序去重过滤的 `filterNasUploadableIdsByLookup`，替换 `IndexAssembly.nasUploadableSongIds` 与重复校验。
- `SongActionController` 上传方法改为委托 Host 的 `uploadSongCloud/uploadSongNas`；`SelectionActionController` 移除重复上传方法与对应 Host 字段；`IndexSheetRouter.uploadPlayerMenuNasSong` 复用 `songActions.uploadNas()`；`SheetHostView` 目标菜单选择统一调用 `uploadActions.uploadMenuCloud/uploadMenuNas`，删除 `onUploadCloudSelected/onUploadNasConnection` 事件及 `Index` 对应回调；`IndexAssembly` 创建并接线 `uploadActions`。
- 新增 `entry/src/test/UploadActionController.test.ets`（8 条）并注册 `List.test.ets`；`WebDavUploadRules.test.ets` 增补过滤顺序/去重断言。
- 自动验证：`scripts/gate.ps1` exit 0（440 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 628/628。
- 人工验收待执行：管理栏/歌曲更多/播放页三处上传各分支（云端、NAS、目标菜单、单连接自动进入与返回、空/陈旧状态 toast）回归正常，面板关闭与选择退出顺序无重复或残留。

## NAS 上传进度移到歌曲封面 progressring（2026-12-16）

- 新增 `viewmodel/NasUploadProgressState.ets` 全局可观察状态（当前上传歌曲/进度、排队 id、完成 id 及 1200ms check 定时器），统一管理上传批次进度。
- `WebDavUploadController`：`startUpload()` 写入进度状态并保留后台任务；`releasePanel()` 在面板关闭时仅解除绑定（上传中不中止、不递增 session、不关闭 client），非上传态清理连接会话；`dispose()` 用于页面销毁中止上传并清空进度；新增 `isUploading()`；移除面板专用进度字段/`progressPercent`/`cancelUpload`/`resetProgress`。`Index.aboutToDisappear` 调用 `nasUpload.dispose()`。
- 点击 `NasUploadBar` 开始上传后通过 `onStarted` 立即关闭面板；`NasUploadSheet` 删除 `UploadingView`/`ProgressBar`/取消按钮与上传进度展示，`aboutToDisappear` 改调 `releasePanel()`；上传中再次打开入口由 `IndexAssembly.openNasUpload` 拦截并 toast `nas_upload_busy`（中英文新增）。
- 封面进度：`CoverDownloadRing` 支持 `queuedIconName`；`SongRow`/`SongCard` 新增 `nasUploadProgress/Queued/Completed` 并在 NAS 下载环优先的前提下复用同一个 `CoverDownloadRing`（行/卡片沿用各自环尺寸与描边）；`SongEntryView` 读取全局上传进度状态并传给行/卡片。
- 测试：新增 `NasUploadProgressState.test.ets`（2 条）与 `WebDavUploadBack.test.ets` 面板释放生命周期 2 条；全量单测 632/632。
- 自动验证：`scripts/gate.ps1` exit 0（441 files 0 errors；lint Errors 0；build SUCCESSFUL）。
- 人工验收待执行：点击上传后面板立即关闭无进度 UI、后台继续上传、行/网格封面排队环/进度环/完成 check（1.2s）、多首与失败处理、上传中重开提示、页面销毁清理、NAS 下载/导入环回归。

## NAS 上传点击歌曲确认取消（2026-12-16）

- `NasUploadProgressState` 新增 `isSongUploadActive(songId)`（当前上传或排队中为 true，完成 check 与其他歌曲为 false）；`WebDavUploadController` 恢复 `cancelUpload()`：设置取消标记、关闭 client、立即 `finishBatch()` 清当前/排队环，服务收尾沿用现有取消 toast（`nas_upload_cancelled` / `nas_upload_cancelled_partial`）。
- `IndexAssembly` 新增 `confirmCancelNasUpload(song)`：根列表 `onTapSong`（管理态选择优先）与二级详情 `onPlayDetailSong` 统一拦截可取消歌曲并弹出 `showConfirmDialog`（标题/确认 `nas_upload_cancel`，取消按钮 `nas_upload_continue`，消息 `nas_upload_cancel_message`，中英文新增后两条文案）；点非本批/已完成歌曲仍正常播放。
- 自动验证：`scripts/gate.ps1` exit 0（441 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 632/632（`NasUploadProgressState.test.ets` 增补 active 状态断言）。
- 人工验收待执行：上传中点击当前/排队歌曲弹确认框；确认后环立即消失、完成歌保留 check、取消 toast 正确；继续上传/关闭弹窗不中断；非本批/完成歌曲点击正常播放；管理态与取消后重开上传回归。

## 清理近期改动遗留死代码（2026-12-16）

- 中英文 `string.json` 同步删除 7 个零引用上传/NAS 资源键：`cloud_audio_upload_song`、`cloud_audio_upload_short`、`cloud_audio_upload_selected`、`nas_upload_short`、`nas_upload_select_connection`、`nas_upload_destination`、`nas_upload_uploading`；仍被引用的 `nas_upload_cancel`、`nas_upload_cancelled`、`nas_upload_cancelled_partial`、`nas_upload_busy`、`nas_upload_continue`、`nas_upload_cancel_message` 等保留。
- `SongActionController.uploadNas()` 内联原 `uploadNasToConnection('')` 逻辑并删除无外部调用的 `uploadNasToConnection` 方法；`UploadActionController`/`NasUploadProgressState`/`WebDavUploadController` 近期成员复查仍被引用，未删；测试专用 helper（`filterNasUploadableSongs`/`filterNasUploadableIds` 等）保留。
- 自动验证：残留扫描无引用；`scripts/gate.ps1` exit 0（441 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 632/632。

## NAS 管理栏“下载并导入”胶囊内容自适应宽度（2026-12-16）

- `LibraryConstants` 移除固定 `MANAGE_DOWNLOAD_PILL_WIDTH = 168`，新增 `MANAGE_DOWNLOAD_PILL_MIN_WIDTH = 112`、`MANAGE_DOWNLOAD_PILL_SIDE_PADDING = 12`。
- `ManageBar` 外层胶囊在 `downloadMode` 下改为 `.width('auto')` 并按模式设置 `constraintSize.minWidth`（下载模式 112，其余 0；maxWidth 仍为 600）；下载内容 Column 移除 `.width('100%')` 并增加左右各 12vp 内边距；高度/圆角/玻璃背景/置灰动画与点击逻辑不变。
- 自动验证：`scripts/gate.ps1` exit 0（441 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 632/632。
- 人工验收待执行：中文胶囊紧凑居中、英文 “Download and import” 单行完整显示、窄屏/宽屏不溢出、其他管理栏模式宽度回归。

## 删除索引槽滚动条并恢复无索引全宽（2026-12-16）

- 删除 `components/library/IndexSlotScrollBar.ets`，移除 `LibraryRootGrid`/`CategoryDetailView`/`PlaylistSongEditor` 中的使用与 else 分支（无字母索引时槽位不再渲染任何滚动条）。
- 恢复“无索引时内容全宽、有索引时索引侧留白 41vp”：`LibraryGridLayout`/`DetailViewData` 默认 `paddingRight = Theme.PAGE_PADDING`；`IndexAssembly.detailViewData`/`rootGridLayout` 按 `letters.length > 0` 计算 `paddingRight` 与列宽/卡片尺寸；`GridMetrics` 方法改为接收 `hasIndex`（无索引两侧均为 `PAGE_PADDING`，有索引索引侧扣 `INDEX_BAR_RESERVED_WIDTH + SONG_ROW_INDEX_GAP`）。
- `LibraryRootGrid`/`CategoryDetailView` 的索引侧 padding 仅在 `indexBarVisible()` 时叠加 `SONG_ROW_INDEX_GAP`；`PlaylistSongEditor` 新增 `indexSidePadding()` 按索引显隐切换；删除已无调用的 `IndexScrollController.detailPaddingRight()` 及其导入。
- 新增 `entry/src/test/GridMetrics.test.ets`（1 条）并注册 `List.test.ets`。
- 自动验证：`scripts/gate.ps1` exit 0（440 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 633/633。
- 人工验收待执行：短列表/搜索/歌单选歌器无索引时内容左右等距占满宽度；字母索引出现时内容平滑让出索引侧 41vp 且索引/左右握持侧正常；索引隐藏后无任何滚动条残留、列宽与卡片尺寸正确。

## 歌单管理态“我的收藏”隐藏复选框并置灰（2026-12-16）

- `PlaylistsViewItem` 新增 `isFavoriteItem()`/`isLockedInManage()`：传入 `CollectionRow`/`CollectionCard` 的 `selectable` 改为 `selection.manageMode && !isFavoriteItem()`，收藏项在管理态不渲染复选框/SelectOverlay（行尾保留箭头），并对整项追加 `.opacity(DISABLED_ACTION_OPACITY)` 置灰；退出管理态恢复原样。
- 后续按“置灰后不响应点击、与 NAS 文件夹一致”调整为：`CollectionRow`/`CollectionCard` 在收藏项管理态追加 `.enabled(!isLockedInManage())`，`handleTap()` 前置 `isLockedInManage()` 直接返回；移除 `onFavoritesBlocked` 事件链（`PlaylistsViewItem` → `PlaylistsView` → `LibraryRootView` → `IndexAssembly`），点击收藏不再触发 toast。
- 仅 `SelectionActionController.confirmDeletePlaylists()` 保留 `favorites_cannot_delete` 防御性兜底（正常 UI 下收藏项不会进入 selectedIds，故不可达）。
- 自动验证：`scripts/gate.ps1` exit 0（440 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 633/633。
- 人工验收待执行：列表/网格歌单管理态收藏项无复选框且置灰且点击/长按无动作、其他歌单可勾选、退出管理恢复正常；全选/删除仅作用于非收藏歌单。

## 统一 CollectionRow/CollectionCard 禁用态参数（2026-12-16）

- `CollectionRow`/`CollectionCard` 新增 `@Param disabled: boolean = false`：组件内部统一应用 `.enabled(!disabled)`、`.opacity(disabled ? DISABLED_ACTION_OPACITY : 1)`、点击/长按回调拦截、禁用态无障碍状态 `disabled_a11y`，并在禁用时隐藏长按自定义动作。
- `PlaylistsViewItem` 改为向 `CollectionRow`/`CollectionCard` 传入 `disabled: isLockedInManage()`，删除组件外 `.enabled/.opacity` 与 `DISABLED_ACTION_OPACITY` 导入；保留 `handleTap` 防御性早退；其他集合/歌曲条目调用方默认 `disabled=false` 不受影响。
- 自动验证：`scripts/gate.ps1` exit 0（440 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 633/633。
- 人工验收待执行：歌单管理态收藏项点击/长按无响应且置灰；其他集合列表默认行为、管理勾选、无障碍与布局无回归。

## 管理态进入/退出置灰过渡动画（2026-12-16）

- 为管理态驱动的静态置灰/恢复透明度补充统一隐式动画 `.animation({ duration: Theme.D_DISABLED, curve: Theme.EASE })`（200ms）：`CollectionRow`/`CollectionCard` 的 `disabled`、`SongEntryView` 的 `disabledRow`（行与卡片）、`LibraryTabs` 根节点 `disabled`、`PlayAllHeader` 播放全部按钮容器与标题行 `manageMode`、`LibraryHeader` 导入 Loading 占位 `manageMode`；`SongEntryView` 补充 `Theme` 导入。
- `ManageBar` 操作项与 `TapButton` 原有的同参数动画保持不变；首次构建不触发隐式动画，仅管理态切换时透明度平滑过渡。
- 自动验证：`scripts/gate.ps1` exit 0（440 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 633/633。
- 人工验收待执行：进入/退出管理态时歌单收藏项、NAS 不可选文件夹、标签栏、播放全部与标题、导入 Loading 占位平滑变灰/恢复；快速切换无残留透明度；列表滚动与其他交互无卡顿。

## 统一管理栏中性操作置灰颜色（2026-12-16）

- 根因：上传/NAS 下载操作容器在图标/文字切换为 `TEXT_3` 后又叠加 `.opacity(DISABLED_ACTION_OPACITY=0.4)`，实际颜色约 0.16 alpha，比只切换颜色的收藏/加入歌单更暗。
- 修复：移除 `ManageBar` 上传分支与下载模式分支容器上的 `.opacity(...)` 与容器级 `.animation(...)`；保留图标 `colorAnimMs` 与文字 `.fontColor(...).animation(...)` 的颜色过渡（200ms + `Theme.EASE`）。屏蔽/删除仍保留 `DANGER + 0.4` 危险样式。
- 自动验证：`scripts/gate.ps1` exit 0（440 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 633/633。
- 人工验收待执行：深/浅色下未选歌时收藏、加入歌单、上传、NAS 下载并导入置灰颜色一致；选中/取消选中同步过渡；危险操作与上传菜单逻辑不变。

## 修复云端音频管理复选框选中状态不切换（2026-12-16）

- 根因：`CloudAudioSheet` 底部“已选 N 首”读取响应式 `selectedIds` 能更新，但 `Checkbox.select` 与行背景读取非响应式 `selectedSet`，且 `LazyForEach` 条目 key 不随选择变化、未收到刷新通知。
- 修复：移除 `selectedSet`，`isSelected`/`syncSelectionDerived`/`allSelected` 统一读取 `@Local selectedIds`；`setSelection` 更新选择后调用 `entrySource.notifyRange(0, entries.length - 1)` 刷新条目，使复选框、行高亮、计数与底部操作按钮同步更新。
- 自动验证：`scripts/gate.ps1` exit 0（440 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 633/633。
- 人工验收待执行：单条勾选/取消、全选/取消全选、批量下载/删除后刷新清空、长列表滚动与合法选中项保留时复选框与计数一致。

## 复用现有规则完善管理页上传行为（2026-12-16）

- `ManageUploadRules` 新增 `isManageCloudUploadEnabled`/`isManageNasUploadEnabled` 与 `ManageUploadAction.DIRECT_CLOUD`；`resolveManageUploadAction` 按当前选中项实际可用目标数决策：仅云端可上传→`DIRECT_CLOUD`，仅单 NAS 可上传→`DIRECT_NAS`，云端+NAS 或多 NAS 连接→`OPEN_MENU`，均不可上传→`NONE`；同步更新 `ManageUploadRules.test.ets` 断言。
- `ManageBar` 复用可用性 helper 并新增 `onUploadCloud` 事件与 `DIRECT_CLOUD` 处理；`LibraryPageView` 的 NAS 可上传统计改用 `filterNasUploadableIdsByLookup`（云端统计已复用 `filterLocalOnlyUploadable`），`LibrarySelectionHost` 新增 `onUploadCloudSelected` 并透传；`IndexAssembly.buildPageHost` 接入 `uploadActions.uploadCloudForSelection()`。
- 自动验证：`scripts/gate.ps1` exit 0（440 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 633/633。
- 人工验收待执行：仅云端可上传直达云端不弹菜单、云端不可上传+单 NAS 直达 NAS、多 NAS/双目标打开目标菜单、目标行置灰与统计一致、上传执行与进度/取消回归。

## 管理页上传图标按选中项实际目标切换（2026-12-16）

- `ManageBar.uploadIconName()` 改为复用 `cloudUploadEnabled()`/`nasUploadEnabled()` 后交给 `resolveUploadTargetKind`/`uploadTargetIconName`：仅云端可上传→`cloud-arrow-up`，仅 NAS 可上传→`externaldrive-3`，两者都可上传或都不可上传（含未选歌）→默认 `upload`；与点击直达/菜单决策一致（取代早先按配置固定的规则）。
- 自动验证：`scripts/gate.ps1` exit 0（440 files 0 errors；lint Errors 0；build SUCCESSFUL）；全量单测 633/633。
- 人工验收待执行：未选歌/均不可上传默认置灰、仅云/仅 NAS 图标切换、双目标默认图标、勾选变化实时切换，点击与图标语义一致且上传/进度/取消回归。

## 修复点击迷你播放器展开封面从屏幕底部飞出（2026-12-16）

- git 排查结论：`MiniPlayer` 封面测量（`globalPosition.y - MINI_PLAYER_LIFT`）、外壳 `.position(y:'100%') + translate(-MINI_PLAYER_LIFT)`、rootOrigin 标记、根 Stack 尺寸与 `morphX/morphY/...` 公式均自初始提交 `90df866` 未改动；`RootOverlayView.ets` 在 `edabf96^` 与 HEAD 字节一致。唯一改动共享封面路径的提交是 `edabf96`（2026-12-16 14:59 +0800，`perf: isolate morph state from root page rebuilds`）：把英雄几何计算从 `Index` 移入 `CoverMorphOverlay`，改由子组件通过 `@Param` 读取 `openProgress`/`miniCoverFrame`/`rootOrigin` 计算；最后正常基线为其父提交 `875ca2b` 或更早。
- 根因：打开分支 `startY`（迷你封面，屏幕下部）大于 `endY`（播放页封面，上部）；当子组件参与几何插值的 `openProgress` 存在跨 `@Param` 同步/负基线偏差时，会沿同一线性公式把起点向下外推到屏幕底部/外部，表现为封面从屏幕底部飞出。
- 修复：新增 `pages/index/CoverMorphGeometry.ets`（`clampHeroProgress` 夹取 [0,1]、`heroLerp`、`heroCoverRadius`），`Index` 新增 `heroActive/heroX/heroY/heroSize/heroRadius/heroScale`，打开/返回英雄转场由 Index 用自身 `@Local openProgress/returnProgress` 与 frame/rootOrigin 直接计算原始数值并传给 `CoverMorphOverlay`；`CoverMorphOverlay` 英雄分支直接使用下发的 `hero*` 数值，滑动 morph 仍由 `MorphState` 在子组件内隔离计算（保留 edabf96 性能收益），移除不再需要的 `miniCoverFrame/rootOriginX/Y/returnFromLyrics` 参数。
- 测试：新增 `entry/src/test/CoverMorphGeometry.test.ets`（3 条）并注册 `List.test.ets`。
- 自动验证：`scripts/gate.ps1` exit 0（441 files 0 errors；lint Errors 0；build SUCCESSFUL；静态门禁通过）；全量单测 636/636。
- 人工验收待执行：列表点击迷你播放器封面/标题/整条从迷你封面原位展开不再从底部飞出；播放页返回/下滑收起准确飞回迷你封面；播放页/歌词页左右滑动跟手 morph 无回归；竖屏/横屏分栏/外屏短屏/列表与网格布局起点正确、旋转后不漂移。

## 最终修复点击迷你播放器封面从屏幕底部飞出并清理诊断日志（2026-12-16）

- 真实根因（模拟器/真机日志 + 逐帧截图模板匹配确认）：打开转场时 `RootOverlayView` 中 `CoverArt` 节点上的 `.position({x,y})` 直接由 `animateTo` 隐式动画插值（中间帧位置按进度位于迷你封面→播放页封面之间），但封面宽高/圆角/内容缩放由 `CoverArt` 子组件内部 `@Param`（`dimension/radius/contentScale`）更新，未进入同一动画上下文而瞬间跳到终态；结果全尺寸封面从迷你播放器所在的屏幕底部位置滑出，而非小封面原位展开。
- 修复：
  - `RootOverlayView` 增加外层动画 `Stack`，统一承载 `.width/.height/.borderRadius/.border/.clip/.position`（全部在 `animateTo` 同一构建上下文内同步插值）；`CoverArt` 新增 `fillParent`（根节点 100% 填充外层动画容器，由外层负责尺寸动画与圆角裁切/描边）与 `contentScaleAnimMs`（共享封面传 `Theme.D_TRANSITION`，其余调用默认 0 不受影响）。
  - 保留此前已实施的 `CoverMorphGeometry`/Index 侧 hero 几何下发与进度夹取、迷你播放器数值 y 定位与真实 `globalPosition` 上报。
- 验证：模拟器与真机 `COVER_DEBUG` 日志确认起点 `miniCoverY = layoutHeight - 78`（如 440x706.67 下 628.67）、终点播放页封面坐标正确；修复后中间帧模板匹配尺寸与位置同步变化（约 713px/848px），用户手动测试已确认修复。
- 清理：删除 `MiniPlayer`/`Index`/`PageTransitionController`/`CoverMorphOverlay`/`RootOverlayView` 全部 `COVER_DEBUG` 日志、临时字段（`debugCoverY/debugLastProgress/debugLastHeroActive`）及相关 `Logger` 导入；清理本机临时帧/脚本与设备 `/data/local/tmp` 诊断文件；源码检索无残留。
- 自动验证：`scripts/gate.ps1` exit 0（441 files 0 errors；lint Errors 0；build SUCCESSFUL；静态门禁通过）；全量单测 636/636。

## 新增功能：WebDAV 局域网 mDNS 发现（2026-12-17，已完成自动验证，待真机验收）

### 实现

- 新增 `service/webdav/WebDavDiscoveryRules.ets`：纯规则与数据类（`WebDavDiscoveryAttribute/Record/Candidate/Prefill`）；`normalizeDiscoveryServiceType`/`isSupportedWebDavServiceType`/`serviceTypeUsesTls`/`discoveryInstanceKey`/`pickDiscoveryTxtPath`/`buildDiscoveryCandidate`/`mergeDiscoveryCandidate`/`removeDiscoveryCandidate`/`buildDiscoveryPrefill`/`discoveryCandidateEndpoint`；仅支持 `_webdav._tcp` 与 `_webdavs._tcp`，TXT `path` 缺失回退 `/`，候选回填保留用户已填名称与非根路径，IPv6 地址加方括号。
- 新增 `service/webdav/WebDavDiscoveryService.ets`：封装 `@ohos.net.mdns`（Kit 导入 `mdns`），创建两个 DiscoveryService、`serviceFound` → `resolveLocalService`（失败时尝试原始 info 兜底）、`serviceLost` 移除、`util.TextDecoder` 解码 TXT、`session/active` 拦截停止后迟到回调；全部创建失败或抛 `BusinessError` 时回调 `onDiscoveryUnavailable`，手动填写不受影响。
- 新增 `pages/index/sheets/webdav/WebDavDiscoveryPanel.ets`（`@ComponentV2`）：顶部「发现局域网设备 / 停止搜索」按钮与 Loading，状态提示（扫描中/无结果/不可用），`ForEach(candidate.instanceKey)` 候选行（名称、`http(s)://host:port/path`、HTTP/HTTPS 标签），点击 `@Event onPick`；`aboutToDisappear` 置 `disposed` 并调用 `service.stop()`。
- 修改 `pages/index/sheets/webdav/WebDavConnectionFormView.ets`：Scroll 顶部嵌入 `WebDavDiscoveryPanel`，新增 `applyDiscovered` 复用 `buildDiscoveryPrefill` + `defaultWebDavPort` 回填 `name/host/useTls/portText/rootPath`，HTTP 时调用 `cancelSelfSigned`；覆盖 NAS 标签页「添加连接」、设置「NAS连接管理」新增/编辑两个入口（共用表单，无需改入口文件）。
- 修改 `entry/src/main/ets/service/webdav/WebDavDiscoveryRules.ets` 对应单测 `entry/src/test/WebDavDiscoveryRules.test.ets`（7 条：服务类型归一化/校验、instanceKey、TXT path、候选构建、非法记录拒绝、合并去重排序/移除、prefill 保留手动字段）并注册 `List.test.ets`。
- 修改 `resources/base/element/string.json` 与 `resources/en_US/element/string.json`：新增 `webdav_discover_action/stop/scanning/hint/empty/unavailable/scheme_http/scheme_https` 共 8 个 key（中英双份）。
- 未改连接模型、存储、云同步、权限（复用已有 INTERNET/GET_NETWORK_INFO）或 WebDAV 客户端；未自动开始扫描，表单销毁/关闭即停止。

### 自动验证

- `scripts/gate.ps1`：exit 0（`check arkts` 444 files 0 errors；`check lint --incremental` Errors 0（19 warning / 2 suggestion 既有基线）；build BUILD SUCCESSFUL；encoding 553 files 0 U+FFFD；invalidation 444/0；schema 8 tables aligned；silent catch 444 files 87 marked / 0 unmarked；V1/V2 444/0）。
- 全量单测：643/643（`Tests run: 643, Failure: 0, Error: 0, Pass: 643, Ignore: 0`），`hvigorw ... test` exit 0；新增 `webdav_discovery_rules` 7 条全部 Success。
- 未执行真机/模拟器 UI 测试（按规则 UI 由用户人工验收；模拟器通常收不到局域网多播）。

### 待人工验收（≤5 条）

1. 真机与发布 mDNS 的 WebDAV 服务（如开启 Bonjour 的群晖 WebDAV Server / macOS WebDAV）同局域网：NAS 标签页 → 添加连接 → 点击「发现局域网设备」，应出现候选设备（名称、地址:端口、HTTP/HTTPS 标签）。
2. 点击候选：自动回填主机、端口、HTTPS 开关（`_webdavs` 为开）、有 TXT path 时回填路径；已填名称/路径保留规则符合预期；「测试连接」与「保存」成功。
3. 设置 → NAS连接管理 → 新增/编辑连接入口同样显示发现面板；手动填写、保存、测试、返回/关闭流程无回归。
4. 无服务/离线/模拟器环境：点击扫描后显示「暂未发现设备，可手动填写」或「无法使用局域网发现，请手动填写」，不阻塞手动填写，无崩溃。
5. 扫描中关闭面板/保存/返回：多播与监听停止（可 `devecocli log --level E` 抽查无应用异常、无持续报错）。

## 修复：发现候选点击后表单输入框不显示已填值（2026-12-17，已完成自动验证，待真机复验）

### 根因与修复

- 根因：`WebDavConnectionFormView` 的 `GroupedField` 为 7 参数按值传递 `@Builder`；按 ArkUI 规则多参数按值传参不会随状态刷新，`applyDiscovered()` 已更新 `@Local name/host/portText/rootPath`（预览/开关/保存值正确），但 6 个 `TextInput` 仍显示旧值。
- 修复（仅 `entry/src/main/ets/pages/index/sheets/webdav/WebDavConnectionFormView.ets`）：
  - 新增文件内 `interface WebDavFormFieldParams`（`:33`）；`GroupedField` 改为单对象参数 `GroupedField(params: WebDavFormFieldParams)` 按引用传递（`:222`），内部全部改读 `params.*`；
  - `build()` 中 name/host/port/path/username/password 6 处调用改为单对象字面量传参，字段参数与事件逻辑保持不变；
  - `applyDiscovered()` 端口改为始终显式显示 `this.portText = \`${prefill.port}\``（`:183`），默认端口 80/443 也可见回填；其余回填逻辑不变。
- 附带修复：`@Monitor('connection')` → `resetFromConnection()` 在同挂载实例上的程序化刷新（同一 Builder 根因）也一并生效。

### 自动验证

- `scripts/gate.ps1`：exit 0（`check arkts` 444 files 0 errors；`check lint --incremental` Errors 0；build BUILD SUCCESSFUL；encoding 553 files 0 U+FFFD；invalidation 444/0；schema 8 aligned；silent catch 87 marked / 0 unmarked；V1/V2 444/0）。
- 全量单测：643/643（Tests run: 643, Failure: 0, Error: 0, Pass: 643, Ignore: 0），`hvigorw ... test` exit 0。

### 待人工验收

1. 真机扫描后点击候选设备：名称（空时）、服务器地址、端口、路径输入框立即显示回填值；HTTPS 开关与地址预览同步；端口为默认 80/443 时也显示数字。
2. 回填后手动继续编辑各字段、切换 HTTP 开关、测试连接、保存：输入/光标正常，保存结果与界面一致。
3. 再次扫描并点击其他候选/编辑已有连接：每次点击输入框均刷新；手动新建/编辑表单无回归。

## 调整：添加连接页「地址预览」位置（2026-12-17，已完成自动验证，待真机验收）

### 实现

- 仅修改 `entry/src/main/ets/pages/index/sheets/webdav/WebDavConnectionFormView.ets`：
  - `build()` 中移除 `Scroll` 外、`ButtonRow()` 上方的 `this.UrlPreview()`（固定底部区域现只保留测试连接/保存按钮）；
  - 在 `Scroll` 内容 `Column({ space: FIELD_GAP })` 中、服务器地址卡片（host/port/path）`.clip(true)` 之后、用户名/密码卡片之前插入 `this.UrlPreview()`（`:544`）；
  - 移除 `UrlPreview` 根节点 `.padding({ top: 12 })`，由父列 `FIELD_GAP=12` 统一间距；预览内部样式、`previewUrl()` 逻辑与无参 `@Builder` 读取方式保持不变。
- 未改文案、发现面板、HTTP/自签开关、连接模型、存储或云同步。

### 自动验证

- `scripts/gate.ps1`：exit 0（`check arkts` 444 files 0 errors；`check lint --incremental` Errors 0；build BUILD SUCCESSFUL（CompileArkTS 实际编译）；encoding 551 files 0 U+FFFD；invalidation 444/0；schema 8 aligned；silent catch 87 marked / 0 unmarked；V1/V2 444/0）。
- 全量单测：608/608（Tests run: 608, Failure: 0, Error: 0, Pass: 608, Ignore: 0），`hvigorw ... test` exit 0；`webdav_discovery_rules` 7 条仍全部通过。注：测试数由 643 变为 608 系本轮期间工作区测试文件被外部移除/修改（`List.test.ets` 去掉 `LocalUnit.test.ets` 与 `SongCollections.test.ets`，另有若干测试文件被改），非本次 UI 改动导致。

### 待人工验收

1. 真机 NAS 标签页「添加连接」与设置 → NAS连接管理（新增/编辑）：地址预览紧接主机/端口/路径卡片下方、用户名卡片上方，底部不再出现预览。
2. 修改主机/端口/路径、切换 HTTP 开关、点选发现候选：预览文本实时更新，格式与复制功能不变。
3. 聚焦用户名/密码唤起键盘与横竖屏/窄屏：预览随滚动内容滚动，底部仅两个按钮且无布局溢出。

## 调整：地址预览改为内联样式并入服务器地址分组（2026-12-17，已完成自动验证，待真机验收）

- 仅修改 `entry/src/main/ets/pages/index/sheets/webdav/WebDavConnectionFormView.ets`：
  - `UrlPreview()` 改为与 `GroupedField` 同构的内联行：`Row({ space: 8 })`，左侧标签宽 `GROUP_LABEL_WIDTH=88`、`F_SECONDARY`/`TEXT_1`，右侧预览文本 `layoutWeight(1)`、`F_SECONDARY`/`TEXT_2`、`maxLines(2)`、省略号与 `copyOption(CopyOptions.LocalDevice)`；去掉原独立标签列、背景框、圆角与描边，改为 `constraintSize({ minHeight: GROUP_ROW_HEIGHT })` + 左右 `GROUP_SIDE_PADDING`、上下 `8` 内边距。
  - 地址卡片内 path 字段 `showDivider` 改为 `true`，并将其后的 `this.UrlPreview()` 放入同一地址卡片 `Column`（host → port → path → 地址预览）；移除卡片外的 `this.UrlPreview()` 调用；删除不再使用的 `SHEET_FIELD_SIDE_PADDING` 导入。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 551 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，当前结果文件 `Tests run: 545, Failure: 0, Error: 0`（本轮期间工作区测试文件被外部改动，用例数量与上一轮 608/643 不同；`webdav_discovery_rules` 仍全部通过）。
- 待人工验收：主机/端口/路径卡片内新增「地址预览」一行，分隔线与左右边距同组内其他行一致；无独立框/背景；修改主机/端口/路径、切换 HTTP/点击发现候选时预览实时更新；长 URL 两行省略且可长按复制。

## 调整：发现局域网设备移到 NAS 连接管理页底部并改为悬浮结果菜单（2026-12-17，已完成自动验证，待真机验收）

### 实现

- `WebDavImportController.ets`（`:88,309-318` 等）：新增 `pendingDiscoveryCandidate` 字段（`startAdd`/`startEdit`/`open`/`cancel`/`handleBack` 表单返回分支清理）；新增 `startAddFromDiscovery(candidate)`（`startAdd(false)` 后暂存候选）与 `takePendingDiscoveryCandidate()`（一次消费）。
- `WebDavConnectionFormView.ets`（`:63-66`）：移除 `WebDavDiscoveryPanel` import 与 Scroll 顶部面板；`aboutToAppear` 在 `resetFromConnection()` 后消费 pending 候选并调用 `applyDiscovered(candidate)`，首次进入即显示预填名称/主机/端口（含默认 80/443）/路径/HTTPS 开关；保留内联地址预览与既有表单逻辑。
- 新建 `pages/index/sheets/webdav/WebDavDiscoveryMenu.ets`：纯展示悬浮菜单内容组件（`@Param scanning/unavailable/candidates` + `@Event onPick`），宽 288vp、标题+扫描 LoadingProgress、状态提示（不可用/扫描中/提示/空态）、`Scroll` 限高 280vp 候选列表（名称、`http(s)://host:port/path`、HTTP/HTTPS 标签、无障碍按钮）；删除不再引用的 `WebDavDiscoveryPanel.ets`。
- `WebDavConnectionListView.ets`：根布局改为列表区 `Column.layoutWeight(1)`（`ListSurface` 内移除末尾「添加连接」ListItem；`EmptyConnections` 去掉重复的添加 action）+ 底部 `BottomActions()` 固定竖排两按钮（上「发现局域网设备」次按钮样式、下「添加连接」主按钮样式，高 42vp，沿用 Theme 样式与无障碍）；发现按钮 `.bindPopup(this.discoveryVisible, { placement: Placement.Top, enableArrow: false, autoCancel: true, mask: true, popupColor: Theme.CARD_SOLID, backgroundBlurStyle: BlurStyle.NONE, radius: Theme.R_CARD, shadow: ShadowStyle.OUTER_DEFAULT_MD, targetSpace: 8, focusable: true, onStateChange })`；发现状态/服务由列表组件持有（`aboutToAppear` 建服务，`aboutToDisappear` 停止并置 `disposed`），`openDiscovery`/`stopDiscovery`/`pickDiscoveredCandidate` 管理扫描、关闭与 `controller.startAddFromDiscovery(candidate)`。
- 复用现有 `webdav_discover_*` 文案（`webdav_discover_stop` 暂未使用保留）；未改发现服务/规则、连接模型、存储、云同步或权限。

### 自动验证

- `scripts/gate.ps1`：exit 0（`check arkts` 444 files 0 errors；`check lint --incremental` Errors 0；build BUILD SUCCESSFUL（CompileArkTS 实际编译）；encoding 551 files 0 U+FFFD；invalidation 444/0；schema 8 aligned；silent catch 87 marked / 0 unmarked；V1/V2 444/0）。
- 全量单测：545/545 通过（`Tests run: 545, Failure: 0, Error: 0`），`hvigorw ... test` exit 0；`webdav_discovery_rules` 7 条仍通过（工作区测试基线期间被外部调整，数量以当前结果为准）。

### 待人工验收

1. 设置 → NAS连接管理（无连接/有连接）：页面底部固定显示「发现局域网设备」（上，次按钮）与「添加连接」（下，主按钮）；空态不再重复显示添加按钮；列表滚动时两按钮保持在底部；「添加连接」仍进入原表单。
2. 点击「发现局域网设备」：上方弹出悬浮菜单（遮罩+圆角卡片），显示扫描中/无结果/不可用提示；发现设备后逐条显示名称、地址:端口、HTTP/HTTPS 标签；点遮罩或返回关闭并停止扫描。
3. 点击候选结果：菜单关闭并进入连接表单，字段预填正确（名称原为空时用服务名、主机、端口显式数字、路径、HTTPS 开关）；补全账号密码后测试连接/保存成功；返回列表后两按钮仍在、再次发现可重新扫描。
4. 回归：导入菜单「新增NAS连接（WebDAV）」连接列表同样显示底部两按钮与悬浮发现；表单内不再显示发现区（NAS 标签页直接添加连接无发现入口符合移出表单预期）；手动新建/编辑、内联地址预览、删除连接无回归。

## 调整：扫描局域网按钮文案、图标与移除提示（2026-12-17，已完成自动验证，待真机验收）

- `WebDavDiscoveryMenu.ets`：移除有结果时显示的「点击设备自动填入地址与端口」提示分支（仅保留不可用/扫描中/空态提示）。
- `WebDavConnectionListView.ets`：底部扫描按钮图标由 `Icon({ name: 'search' })` 改为 `SymbolGlyph($r('sys.symbol.AI_search'))`（`fontSize` 18vp、`ACCENT` 着色、`SINGLE` 渲染策略）。
- `resources/base/element/string.json`、`en_US/element/string.json`：`webdav_discover_action` 中文改为「扫描局域网」、英文改为「Scan LAN」（底部按钮、悬浮菜单标题与无障碍共用）；删除已无引用的 `webdav_discover_hint` 键。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，当前结果 545/545 通过。
- 待人工验收：NAS连接管理底部按钮显示「扫描局域网」+ AI_search 图标；悬浮菜单仅在有结果时直接展示候选列表、不再显示提示文案；点击结果进入预填表单无回归。

## 优化：音乐文件夹面板布局（2026-12-17，已完成自动验证，待真机验收）

- 仅修改 `entry/src/main/ets/pages/settings/SettingsSheets.ets`（`SettingsFolderSheet`）：
  - `FolderRow` 元信息列：标题行改为 `Row`（文件夹名 `layoutWeight(1)` + 右侧 `SettingsFolderSongCount` 徽标），路径/同步进度单独占第二行并 `width('100%')`，长路径不再被徽标挤压；卡片其余（图标块、尾部同步/移除、分隔线、自动同步 Toggle、卡片材质）不变。
  - `FolderContent` 底部操作区：裸文本行「添加文件夹」改为 `Button({ type: ButtonType.Capsule, stateEffect: true })` 次级胶囊按钮（`plus` 18vp 粗体绿色 + `F_SECONDARY` Medium 绿色文字、`ACCENT_LT_GLOW` 底、`STROKE_ACCENT` 1vp 描边、40vp 高、保留禁用透明度/`enabled`/无障碍/点击守卫）；「全部同步」主按钮保持样式与逻辑、文字加 `fontWeight(Medium)`；两按钮统一包入 `Column({ space: 8 })` + `padding({ top: 8 })`，移除各自 `margin`。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，当前 545/545 通过。
- 待人工验收：设置 → 存储 → 音乐文件夹（空/非空、深/浅主题、中英文）底部「添加文件夹」浅绿描边胶囊在上、「全部同步」绿色主胶囊在下，等宽同高间距 8vp；卡片名称右侧显示「N 首」徽标、路径独占整行；同步进度/禁用态/逐项同步/自动同步/移除/添加流程无回归。

## 优化：音乐文件夹卡片视觉打磨（二）（2026-12-17，已完成自动验证，待真机验收）

- 仅修改 `entry/src/main/ets/pages/settings/SettingsSheets.ets`（`SettingsFolderSheet`）：
  - 常量：`FOLDER_LIST_GAP` 10→12、`FOLDER_ICON_BOX` 40→44、`FOLDER_ICON_SIZE` 20→22。
  - 新增 `isFolderSyncing(uri)` helper，统一替换尾部 loading 与进度文案中的同步中判断；卡片 `.border` 在同步中切为 `Theme.STROKE_ACCENT`、平时 `Theme.WHITE_06`。
  - 图标块圆角 `R_THUMB`(8) → `R_ROW`(12)；同步中 `LoadingProgress` 改 `SPINNER_SIZE_SMALL`(18)；单文件夹同步按钮改为 `visualSize: 32` 圆形浅底（`Theme.WHITE_05`）+ `ICON_SIZE_SMALL`(18) 图标（`TEXT_2`），移除按钮保持原裸图标样式。
  - 卡片内边距由四周 14 改为 `left/right/top 14、bottom 8`；背景/圆角/阴影/分隔线/自动同步行不变。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，545/545 通过。
- 待人工验收：深/浅主题下卡片 44×44 圆角 12 图标块、卡片底部更紧凑与 12vp 间距协调；单文件夹同步中卡片淡绿描边 + 18vp 绿色 loading + 绿色进度文案，完成后恢复描边与 32vp 圆形浅底刷新按钮；同步/移除/自动同步/添加/全部同步命中区与行为无回归。

## 修复：统一 NAS连接管理与音乐文件夹底部按钮下方净空（2026-12-17，已完成自动验证，待真机验收）

- 原因：两者 `SheetScaffold` 的 `bottomInset` 都是 `SETTINGS_SHEET_BOTTOM_PADDING(12) + safeBottom`，但 `SettingsFolderSheet` 用 `SheetPadPreset.COMPACT`（presetBottom=0 → 净空 12+safeBottom），`SettingsNasSheet` 用 `SheetPadPreset.STANDARD`（presetBottom=`SHEET_BOTTOM_PADDING` 28 → 列表页净空 40+safeBottom，多 28vp）。
- 修复：仅修改 `entry/src/main/ets/pages/settings/SettingsSheets.ets` 中 `SettingsNasSheet.build()` 的 `padPreset`：`SheetPadPreset.STANDARD` → `SheetPadPreset.COMPACT`。列表页净空变为 12vp+safeBottom 与音乐文件夹一致；`COMPACT` 与 `STANDARD` 的 `presetTop()` 同为 `SHEET_TOP_PADDING`，顶部不变；表单视图因显式 `bottomPadding: 16` 覆盖预设，底部与键盘避让不变。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，545/545 通过。
- 待人工验收：设置中对比「NAS连接管理」列表与「音乐文件夹」二级页底部按钮下缘到安全区距离一致（12vp+safeBottom）；两页顶部标题/列表起始位置不变；NAS 新增/编辑表单（含键盘弹出）底部按钮与导入菜单 WebDAV 面板不受影响。

## 版本号更新：1.5.0 → 1.5.1（2026-12-17）

- `AppScope/app.json5`：`versionName` 1.5.0 → 1.5.1；`versionCode` 1000021 → 1000022；`buildVersion` 保持 "1"。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，545/545 通过；构建产物 `merge_profile/process_profile/res/package` 生成的 `module.json` 已确认 `"versionCode": 1000022, "versionName": "1.5.1"`。
- 待人工验收：真机覆盖安装成功，系统应用信息/关于页显示版本 1.5.1。

## 单测精简 Batch1+2 安全清理（2026-12-17）

- 审计 107 个测试套件/636 条用例后执行安全精简，只修改 `entry/src/test` 与 `List.test.ets`，不动生产代码：
  - Batch1 删除：整文件删除 `SongCollections.test.ets`（6 条无生产调用 collect* + 已被 PlayerQueries 覆盖的过滤）、`LocalUnit.test.ets`（模板冒烟），并从 `List.test.ets` 取消注册；局部删除 `SongRemovalMath.nextIndexAfterRemoval` 4 条、`NasNameOrder.mergeNasSongsPreservingOrder` 3 条、`LibraryTabs.nasTabVisibilityChanged` 1 条、`LibraryModel` blocked/flatten 3 条、`LibrarySearch` 死包装等价 1 条、`PlayerQueries.sorted_songs` 1 条、`Id3CoverParsing` 死包装 1 条及相关断言、`Mp3DurationParsing.mp3FrameLength` 1 条、`LrcImport` 文件名委托 1 条、`WebDavUploadRules.maps_content_types` 1 条与死 filter 断言、`LocateScrollPlan.sameStringArray` 1 条、`FlacMetadataParsing` 两条 Vorbis 直接测试、`CloudLibraryMerge` 底层 badge 直接测试 8 条（在 `CloudLibraryRules` 包装测试补收藏成员 pending 断言），共减少 35 条。
  - Batch2 表驱动合并 19 个文件（`CloudAudioFeedback`、`WebDavErrorMapping`、`WebDavPasswordState`、`MatchScoring`、`CloudChangeTables`、`CloudOwnedKeysRules`、`CloudAudioEntry`、`CloudPlaylistDeleteQueue`、`MissingSongs`、`PlayerPreferenceRules`、`PlaybackSessionRules`、`CloudLibraryMerge`、`CloudSyncPresentation`、`WebDavDedup`、`WebDavStreamRules`、`LrcImport`、`FolderSongCounts`、`CloudUploadJournalRules`、`ImportDedupe`），保留全部原输入/期望与分支断言，再减少 63 个 it。
  - 清理 Batch1 后遗留的空 describe 块（`nextIndexAfterRemoval`、`filterSongs`、`flattenSongGroups`）与未使用导入；`List.test.ets` 同步移除 2 个整文件注册，并与工作区并行新增的 `WebDavDiscoveryRules` 套件共存（当前 106 个已注册套件）。
- 自动验证：`scripts/gate.ps1` exit 0（444 files checked 0 errors；lint Errors 0；BUILD SUCCESSFUL；静态门禁通过）；全量单测 **545/545**（原 636 - 本轮 98 = 538，另有工作区并行新增的 `WebDavDiscoveryRules` 7 条，合计 545；Failure 0 / Error 0）。

## 修复：NAS 连接列表下拉刷新不显示 loading 图标（2026-12-17，已完成自动验证，待人工验收）

- 根因：`ListSurface.ets` 的 `RefreshHint()` 固定返回 0 高度空 `Row`，NAS 连接列表 `WebDavConnectionListView` 虽传入 `pullToRefresh: true`/`refreshing`，刷新时不会渲染任何加载指示器。
- `entry/src/main/ets/components/ListSurface.ets`：对齐 `GridSurface` 新增 `REFRESH_TRIGGER_OFFSET=64`、`REFRESH_INDICATOR_HEIGHT=44`、`@Param showRefreshIndicator: boolean = false`；`RefreshHint()` 为 true 时渲染 100% 宽、44vp 高居中的 `LoadingProgress`（`Theme.SPINNER_SIZE_MEDIUM`、`Theme.ACCENT`），false 保持 0 高度；`.refreshOffset` 改用常量。
- `entry/src/main/ets/pages/index/sheets/webdav/WebDavConnectionListView.ets`：`ListSurface` 传入 `showRefreshIndicator: true`。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 551 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 545, Failure: 0, Error: 0, Pass: 545`。
- 待人工验收：NAS 连接列表（设置→存储→NAS连接管理 / 导入音乐→新增 WebDAV 连接）下拉刷新时列表保持可见、顶部显示 ACCENT 转圈 44vp 刷新头，刷新结束后收起；空连接列表同样可见；歌单歌曲编辑器列表无布局/滚动变化。

## 优化：切歌背景交叉淡入淡出（2026-12-17，已完成自动验证，待人工验收）

- 根因：`Background.ets` 切歌时顺序执行“旧图 50ms 淡出到透明 → 16ms 空隙 → 新图 50ms 淡入”，中间出现完全透明暗闪；顶部注释原为“450ms 淡入”。
- 改造 `entry/src/main/ets/components/Background.ets`：
  - 新增双层状态：底层 `pixelMap`/`currentPath` + 顶层 `nextPixelMap`/`nextPath`/`nextOpacity`/`fading` + `settleTimer`、`BACKGROUND_SETTLE_DELAY_MS=20`；移除 `currentOpacity`、`pendingPixelMap`、50ms/16ms 阶段常量与 `startSequentialCoverFade()`。
  - 切歌换封面改为 `startCrossfade()`：旧封面留在底层，新封面叠加在顶层用 `Theme.D_TRANSITION=450ms` + `Theme.EASE` 从 0 淡入到 1；动画结束（450+20ms）后底层替换为同图，再延迟 20ms 清理顶层，避免结束闪帧；过渡期间把仍在途的顶层提升为底层，快速连续切歌不回跳旧封面。
  - `loadCover()` 按 `currentPath`/`nextPath` 早返回：同封面切歌直接取消/跳过过渡；目标已在过渡中直接返回；非切歌封面更新保持不重建；同一首歌封面异步补全直接替换底层不播放过渡；首次加载保留 450ms `coverOpacity` 淡入；`clearCover()`/`aboutToDisappear()` 清理双层状态与定时器并使加载 token 失效。
  - 暗色背景渲染改为 1-2 个模糊 `Image` 层（底层常驻 + 过渡期顶层），整体 `coverOpacity` 及所有遮罩/浅色分支不变；更新顶部注释。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；仅 `Background.ets` 新增两条 effectKit blur suggestion；build SUCCESSFUL；encoding 551 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 545, Failure: 0, Error: 0, Pass: 545`。
- 待人工验收：不同封面切歌时背景 450ms 平滑交叉淡入淡出、无暗场闪烁/硬切；同专辑同封面连续切歌不闪不重播淡入；快速连续切 3-5 首最终背景与当前歌曲一致、无旧图遮挡/半透明残留；默认封面/无封面切换、封面异步补全、浅色模式、播放页↔设置页返回均正常；过渡期间无明显卡顿掉帧。

## 修复：切歌背景交叉淡入完成瞬间闪一下（2026-12-17，已完成自动验证，待人工验收）

- 根因（替代此前单组 `pixelMap`/`nextPixelMap` 并在结束时换底层+清顶层的方案）：过渡结束回调在同一帧修改正在显示的底层 `Image` 的 `PixelMap` 并移除顶层，可见节点重新绑定图片源/模糊合成时可能闪一帧旧图或空白；当前歌曲封面异步补全的直接替换分支也有同样瞬时换源风险。
- 重构 `entry/src/main/ets/components/Background.ets` 为双槽双层缓冲：
  - 状态改为固定 A/B 两个 `@Local` 槽位：`layerAPixelMap`/`layerAOpacity`、`layerBPixelMap`/`layerBOpacity`，加 `activeLayer`（0/1 当前可见槽）、`currentPath`/`nextPath`、`fading`、`fadeTimer`；移除 `pixelMap`/`hasCover`/`coverOpacity`/`nextPixelMap`/`nextOpacity` 及 `baseCoverOpacity()`/`nextCoverOpacity()`。
  - 渲染改为两个始终存在的固定槽位 `Stack`（A 在下、B 在上），每槽仅含单张模糊 `Image`，槽位外层使用各自 opacity 字段；清理旧槽不会重建可见槽节点。
  - `startInitialCover()`：首次加载放入槽 A，opacity 0→`Theme.BG_COVER_OPACITY` 450ms 淡入。
  - `startCrossfade()`：若已有过渡先 `cancelTransition()`；out=activeLayer、in=1-activeLayer；为 in 槽设置新 `PixelMap`、opacity 0；同一 `animateTo(450ms, Theme.EASE)` 内 out→0、in→`Theme.BG_COVER_OPACITY`；动画结束（450+20ms）校验 token 后只切换 `activeLayer=in`、更新 `currentPath`/`fading` 并 `clearLayer(out)`，不改动可见层图片源与透明度。
  - 当前歌曲封面异步补全（`!songChanged` 且已有当前层）也改走 `startCrossfade()`，不再直接替换可见 `Image` 的 `PixelMap`；同封面切歌与过渡中目标仍早返回，`cancelTransition()` 恢复 active 槽目标透明度并清 incoming 槽，`clearCover()`/`aboutToDisappear()` 清理双槽与定时器并使 token 失效。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；`Background.ets` 两条既有 effectKit blur suggestion；build SUCCESSFUL；encoding 551 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 545, Failure: 0, Error: 0, Pass: 545`。
- 待人工验收：切歌背景淡入完成后不再闪一下（无单帧空白/旧图回闪/亮度阶跃）；旧图淡出与新图淡入平滑；在线/NAS 封面异步补全背景无闪帧；同封面切歌不闪；快速连续切 3-5 首最终背景与当前歌曲一致、无残留；首次进入/默认封面/浅色模式/页面往返正常。

## 修复：背景双槽淡入淡出无动画（2026-12-17，已完成自动验证，待人工验收）

- 根因：`startCrossfade()`/`startInitialCover()` 在同一 JS 任务里挂载新图层 `Image` 后立刻调用 `animateTo`；V2 下新挂载节点与显式动画同帧启动会被当帧渲染吞掉（与 `PlayingBadge.scheduleVisibilityAnimation()` 的既有经验一致），新图层直接以终态出现，背景像瞬切；且 `animateTo` 闭包内通过 helper 方法间接写 `@Local`，改为闭包内直接字段赋值以保证动画稳定捕获。
- 修改 `entry/src/main/ets/components/Background.ets`：
  - 新增 `BACKGROUND_ANIMATION_START_DELAY_MS = 0` 与 `startTimer` 字段；`stopTimers()` 同时清理 `startTimer` 与 `fadeTimer` 并递增 `fadeToken`。
  - `startInitialCover()`：设置槽 A 图片与 `layerAOpacity=0` 后，用 `startTimer = setTimeout(..., 0)` 延迟一帧，token 校验后在 `animateTo` 内直接赋值 `this.layerAOpacity = Theme.BG_COVER_OPACITY`。
  - `startCrossfade()`：先清理/挂载 incoming 槽（opacity=0）并把 out 槽明确设为 `Theme.BG_COVER_OPACITY`；`fading=true`、`nextPath=path` 后延迟一帧再启动 `animateTo`，闭包内根据 `outLayer` 直接赋值 `layerAOpacity`/`layerBOpacity` 完成旧槽 A→0、新槽 0→A；动画启动后设置 `fadeTimer`（450+20ms）校验 token 后切换 `activeLayer=inLayer` 并仅清理完全透明的旧槽（保持可见层不换源防闪帧）。
  - `cancelTransition()`：`stopTimers()` 同时取消未启动/进行中的定时器；若 `fading` 将 active 槽恢复为 `Theme.BG_COVER_OPACITY`、清理 incoming 槽并重置路径/状态。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；`Background.ets` 两条既有 effectKit blur suggestion；build SUCCESSFUL；encoding 551 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 545, Failure: 0, Error: 0, Pass: 545`。
- 待人工验收：切歌背景恢复 450ms 平滑交叉淡入淡出（旧图渐隐、新图渐显，无瞬切）；过渡结束无闪一下/亮度跳变；首次进入淡入可见；封面异步补全平滑；同封面切歌不闪；快速连续切 3-5 首最终背景正确无残留；浅色模式与页面往返正常。

## 修复：背景交叉淡入末尾清晰度跳变（2026-12-17，已完成自动验证，待人工验收）

- 根因：`startCrossfade()` 在 `animateTo` 启动后按固定 `450+20ms` 的 `fadeTimer` 清理旧图层；实际动画起播受帧调度影响可能晚于调用时刻，固定定时器可能提前到达并移除仍有少量残留透明度的旧图层，双图层混合突然变成单层，观感上出现清晰度/重影跳变。
- 修改 `entry/src/main/ets/components/Background.ets`：
  - 原 `BACKGROUND_SETTLE_DELAY_MS=20` 改为 `BACKGROUND_FINISH_FALLBACK_MS=100`，仅作为 `onFinish` 未触发时的兜底收尾余量，避免提前截断动画。
  - 新增 `finishCrossfade(fadeToken, outLayer, inLayer)` 幂等收尾：校验 token → `fadeToken++`（使 `onFinish` 与兜底定时器只生效一次）→ 清理 `fadeTimer` → 切换 `activeLayer=inLayer`、`currentPath=nextPath`、`nextPath=''`、`fading=false` → 仅清理 opacity 已为 0 的旧槽 `outLayer`（不改动可见新层）。
  - `startCrossfade()` 的 `startTimer` 回调中：先注册兜底 `fadeTimer`（`Theme.D_TRANSITION + BACKGROUND_FINISH_FALLBACK_MS`），再启动 `animateTo`，两处分支均传入 `onFinish: () => { this.finishCrossfade(fadeToken, outLayer, inLayer); }`；动画闭包仍为直接 `@Local` 字段赋值，`startTimer` 延后一帧启动逻辑不变。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；`Background.ets` 两条既有 effectKit blur suggestion；build SUCCESSFUL；encoding 551 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 545, Failure: 0, Error: 0, Pass: 545`。
- 待人工验收：切歌背景交叉淡入淡出全程平滑，临近末尾不再出现清晰度/重影跳变或亮度突变；过渡结束无闪一下；快速连续切歌、同封面切歌、封面异步补全、首次进入淡入、浅色模式与页面往返正常，无旧图层提前清层或残留。

## 修复：背景末尾清晰度跳变仍存在（2026-12-17，已完成自动验证与模拟器抽测，待人工验收）

- 用户反馈 `onFinish` 收尾后“没有改善”进一步定位：末尾变化并非定时提前，而是收尾阶段对旧图层/子节点的清理以及容器 `Stack.opacity` 与模糊图层的组合渲染导致可见新层被重绘/合成方式变化，视觉上出现清晰度跳变。
- 修改 `entry/src/main/ets/components/Background.ets`：
  - 渲染结构：把 `.opacity(layerAOpacity/layerBOpacity)` 从外层槽位 `Stack` 移到内部 `Image` 自身，槽位容器不再带透明度；保留固定 A/B 两槽与条件图片节点。
  - `finishCrossfade()`：动画完成时只更新逻辑状态（`activeLayer=inLayer`、`currentPath=nextPath`、`nextPath=''`、`fading=false`），**不再清理/移除旧图层**；旧图层 opacity 已为 0，保持其节点与图片直到下一次过渡复用该槽位时由 `startCrossfade()` 的 `clearLayer(inLayer)` 清理，动画结束前后可见 UI 树无任何变化（消除结束瞬间重绘/清晰度跳变）。
  - `cancelTransition()`：仅在 `fading` 为 true 时恢复 active 槽透明度并清理 incoming 槽；空闲状态（`fading=false`）调用不再清理保留的透明旧槽，避免 `loadCover()` 同路径早返回等触发无意义清理。
  - 保留 `startTimer` 延后一帧启动、`animateTo` 双槽直接赋值、`onFinish` + 100ms 兜底收尾与 token 幂等保护。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 551 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 545, Failure: 0, Error: 0, Pass: 545`。
- 模拟器抽测：Pura X `127.0.0.1:5555` 安装新包后点击下一首，on-device 连续截图（约 110ms/帧）确认背景跨多帧平滑渐变且到终帧后画面稳定（帧差 0），无中间跳帧。
- 待人工验收：真机切歌背景末尾不再出现清晰度/重影跳变；过渡全程平滑、结束无闪一下；快速连续切歌/同封面/封面异步补全/首次淡入/浅色模式正常。

## 修复：背景模糊关闭系统自适应（2026-12-17，已完成自动验证，待人工验收）

- 根因（SDK 文档依据）：`CommonMethod.blur` 的 API 19+ 重载第三参 `SystemAdaptiveOptions` 默认 `{ disableSystemAdaptation: false }`；系统会在低算力设备上根据负载（如切歌动画瞬时升高）自动把 blur 降级为低算力替代实现，动画结束负载下降后再恢复高质量模糊，造成临近动画末尾的清晰度跳变——此前调整收尾时机、清理旧层、opacity 归属均不涉及模糊质量，因此无改善。
- 修改 `entry/src/main/ets/components/Background.ets`：
  - 新增 `const BACKGROUND_BLUR_SYS_OPTIONS: SystemAdaptiveOptions = { disableSystemAdaptation: true };`（工程 SDK 26.0.0，API 19 可用）。
  - A/B 两槽背景封面 `Image` 的 `.blur(VisualLevel.backgroundBlur())` 改为 `.blur(VisualLevel.backgroundBlur(), undefined, BACKGROUND_BLUR_SYS_OPTIONS)`，锁定动画全程模糊质量；保留双槽交叉淡入、`onFinish`+兜底收尾、结束不清理透明旧槽、Image 自身 opacity 等此前改动。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；`Background.ets` 两条既有 effectKit blur suggestion；build SUCCESSFUL；encoding 551 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 545, Failure: 0, Error: 0, Pass: 545`。
- 待人工验收：在可复现问题的设备上安装新包反复切歌，背景交叉淡入淡出全程模糊质量一致，临近末尾不再突然变清晰/变糊；首次进入、同封面切歌、快速连续切歌、封面异步补全、浅色模式与页面往返正常。

## 清理：背景动画 troubleshooting 遗留代码（2026-12-17，已完成自动验证）

- 真实根因确认是 `.blur` 系统自适应降级（已通过 `BACKGROUND_BLUR_SYS_OPTIONS.disableSystemAdaptation=true` 修复），此前为排查清晰度跳变加入的规避逻辑无效，予以清理：
  - `entry/src/main/ets/components/Background.ets` `finishCrossfade()`：恢复动画结束时 `this.clearLayer(outLayer)`，重新使用 `outLayer` 参数并释放已透明旧槽的 PixelMap 引用，不再长期保留透明旧图层；更新收尾注释。
  - `cancelTransition()`：移除 `if (!this.fading) return;` 提前返回规避；现在始终停止定时器，过渡中恢复 active 槽 opacity/清空 `nextPath`/`fading=false`，并清理 incoming 槽。
  - 删除“移除旧层导致清晰度跳变”“容器 opacity 叠加导致清晰度跳变”等过时误导注释，仅保留 blur 系统自适应的根因注释；保留有效实现（双槽缓冲、`startTimer` 延迟一帧起播、`onFinish`+100ms 兜底、`Image` 自身 opacity、`disableSystemAdaptation: true`）。
  - 清理本轮诊断临时文件：模拟器 `/data/local/tmp/f*.jpeg|g*.jpeg|h*.jpeg|a.jpeg|test.jpeg` 与本机 `%TEMP%\deveco\` 下对应抓帧文件及 `layout*.json`。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 551 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 545, Failure: 0, Error: 0, Pass: 545`。
- 待人工验收（回归）：清理后切歌背景仍为 450ms 平滑交叉淡入淡出，末尾无清晰度跳变/闪一下；快速连续切歌无错层或残留；同封面切歌、封面异步补全、浅色模式与页面往返正常。

## 诊断：模拟器采集背景模糊跳变日志（2026-12-17，日志已采集并清理临时日志）

- 证据日志：`.ai/evidence/background-blur-debug.log`（已过滤保留 NightSea 相关日志，含目标歌曲两次切换与对照歌曲 Burning 一次切换）。
- 临时加入 `BG_DEBUG` 日志后安装 Pura X 模拟器 `127.0.0.1:5555`，清空 hilog 并点击“新疆名歌 羊肉串香又香”采集；采集后已移除全部 `BG_DEBUG` 日志与 `Logger` 导入。
- 关键发现：
  1. 目标歌曲无封面（`coverPath` 为空，path=`__default_artwork__`，`default=true`）；切歌时 `monitor songId` 与 `monitor uiVersion` 在同一毫秒同时触发两次 `loadCover(true)`，两次均开始加载默认封面，但 token 机制丢弃其中一次，仅启动一次交叉淡入（`out=0→in=1`，17.778→18.249，耗时 471ms），**没有出现**过渡中二次加载/`CANCEL_ACTIVE_TRANSITION`。
  2. 对照歌曲 Burning（真实封面 `cv_8daf50da_14ff61.png`，缓存 24ms）同样为单次交叉淡入（00.678→01.160，耗时 482ms），无二次过渡。
  3. 目标歌曲每次切换都会在动画结束约 0.56–0.66s 后出现 `[Cover] all sources miss` → `monitor coverVersion` 递增（cv=0→1、1→2）→ `loadCover(false)` path 仍为 `__default_artwork__` → `loadCover early same-current` → 调用 `cancelTransition()`（`fading=false` 的无意义取消）；即目标歌曲存在晚到的 coverVersion/重建与多余状态清理，可能触发背景重建/模糊渲染刷新。
  4. 除上述晚到事件外，背景只执行一次正常的双槽 opacity 交叉淡入，没有错误重启或层切换。
- 结论：模糊跳变不是交叉淡入被二次取消/重启导致；重点怀疑对象为 (a) 无封面歌曲的晚到 `coverVersion` 触发 Background 重建及 `cancelTransition()` 状态抖动（每次切到该歌必现），(b) 单次交叉淡入中 runtime `.blur()` 在双 Image 透明度动画下的渲染/合成表现。下一步可在切换结束阶段屏蔽同路径 `coverVersion` 引起的重建/清理，或在渲染层改用预模糊/单层方案验证。
- 自动验证（移除日志后）：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 551 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 545, Failure: 0, Error: 0, Pass: 545`。

## 诊断：NAS 上传取消后仍有持续上传流量（2026-12-17，已确认线上 bug，证据已留存）

- 证据日志：`.ai/evidence/nas-upload-cancel-debug.log`（App WD_DEBUG + 限速本地 WebDAV 探针服务端字节日志）。
- 复现过程：在模拟器 Pura X `127.0.0.1:5555` 上添加临时连接 `ProbeNAS`（`http://192.168.3.14:18081`）指向本机限速 WebDAV 探针（约 360KB/s），上传「Mustang cabriolet」`Paris Brune - Mustang cabriolet.flac`（161,280,586 字节），传输中点击歌曲确认取消；测试后已删除 `ProbeNAS`、停止探针服务并清理临时文件/脚本。
- 关键日志与结论：
  - 13:05:18.779 开始 PUT；13:05:34.737 用户确认取消，`cancelUpload → closeClient → client.close → request.destroy()` 在 13:05:34.737 完成（日志 `client.close destroy done`），没有异常。
  - `destroy()` 后原生上传**并未停止**：App 侧 `dataSendProgress` 仍持续回调（日志 `send AFTER_CANCEL ... closed=true cancelled=true`，13:05:34.893→13:05:38.742 已从 6,225,920 增至 7,536,640 字节，约 1.3MB/3.85s），`request.request()` 的 Promise 一直未 reject（无 `put catch`/`put finally`）。
  - 服务端在取消时刻（elapsed≈15.6s，约 5.5MB）后继续以原速率接收：直到 13:06:20 强停 App 前 elapsed=61.25s 已收到 21,463,040 字节，取消后又收了约 16MB；强停前未收到完整 161MB 是因为主动杀掉 App 进程而非 cancel 生效。
  - 结论：应用侧取消链路本身已执行到位，但 HarmonyOS `http.HttpRequest.destroy()` 对正在进行的大 ArrayBuffer PUT 请求未中止底层上传任务，且 Promise 不 settle；导致取消只是 UI 层停止（清空进度/提示取消），当前文件仍会继续上传，取消期间后台任务 `retainOnDemandTransfer` 也一直占用。
- 修复建议（下一轮）：`@ohos.net.http` 的 PUT 无法可靠中止大文件上传；需要改用可真正中止的传输方式（例如基于 `socket.constructTCPSocketInstance()` / `constructTLSSocketInstance()` 实现 WebDAV PUT 的流式分块发送，取消时 `close()` 断开连接即可停止流量；或接入支持 Request 取消的传输 API），并把 `WebDavUploadController.cancelUpload` 的收尾与真正断连绑定，避免 UI 已取消但文件被完整上传到 NAS。
- 自动验证（移除 WD_DEBUG 后）：`scripts/gate.ps1` exit 0（check arkts 444 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 551 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 545, Failure: 0, Error: 0, Pass: 545`。

## 修复：NAS 上传取消后仍继续传输（2026-12-17）

- 原因：`http.HttpRequest.destroy()` 对在途 ArrayBuffer PUT 不中止底层传输且 Promise 不 settle，取消只停了 UI 状态。
- 实施：新增 `entry/src/main/ets/service/webdav/WebDavPutSocket.ets`，PUT 改用 `@ohos.net.socket` 的 TCP/TLS Socket 分块发送（64KB 分块、逐块进度、HTTP/TLS、自签名跳过证书校验、域名 DNS 解析、IPv4/IPv6、写超时 120s）；`WebDavClient.put` 改为通过套接字发送原生 HTTP/1.1 PUT 请求并解析响应状态行（200/201/204），底层错误/断连/超时映射为 `WebDavError`；`WebDavClient.close()` 增加 `activePutAbort` 回调，取消时立即 `close()` 套接字真正断开连接并结算在途发送/响应 Promise。PROPFIND/MKCOL/下载保持原 http 实现不变。
- 端到端验证（模拟器 Pura X + 限速本地 WebDAV 探针，~360KB/s，Mustang cabriolet FLAC 161,280,586 字节）：上传进行中确认取消后，App 立即断开连接，服务端在 51,314,688/161,280,586 字节收到 `PUT_EOF`/`PUT_INCOMPLETE` 后不再增长（取消后 0 字节继续传输）；对照修复前取消后仍持续收到 16MB 直到强停。完成上传路径也验证可收到 201 并正常结束（Burning 29,782,402 字节 `PUT_END`）。证据：`.ai/evidence/nas-upload-cancel-fix.log`（探针服务端日志）。测试用临时连接 `ProbeNAS`、探针服务、临时文件已清理。
- 已知限制：TLS 套接字按 IP 连接且框架 `TLSConnectOptions` 不支持显式 SNI/主机名校验参数，域名证书 HTTPS 服务器可能校验失败；常见 Self-signed/IP 直连 NAS 已验证路径可用，建议后续真机验收 HTTPS 场景。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 445 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 552 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 545, Failure: 0, Error: 0, Pass: 545`。

## 修复：WebDAV PUT 迁移 RCP，消除 HTTPS 域名/SNI 限制（2026-12-17）

- 实施前已按要求提交当前工作区：commit `2a0ae9a fix: cancel NAS upload traffic and polish library/NAS UI`。
- 实施：新增 `entry/src/main/ets/service/webdav/WebDavRcpPut.ets`，通过 `@kit.RemoteCommunicationKit`（`rcp.createSession`/`rcp.Request`/`session.fetch`）发送 PUT，完整 URL 保留域名用于 SNI/Host/证书主机名校验；`security.remoteValidation` 按 `allowSelfSigned` 在 `'skip'` 与 `'system'` 间切换；`tracing.httpEventsHandler.onUploadProgress` 上报进度；`transfer` 设置 `autoRedirect:false`、`connectMs:15000`、`transferMs:24h`、`inactivityMs:120000`；`cancel()` 调用 `session.cancel(request)` + `session.close()` 立即断流。`WebDavClient.put` 委托 `WebDavRcpPut`，`close()` 调用 `activePut.cancel()`；删除 `WebDavPutSocket.ets`。`WebDavErrorMapping.webDavErrorKindForCode` 增加 RCP `1007900xxx` 错误码映射并在 `WebDavErrorMapping.test.ets` 补充断言（取消/DNS/超时/TLS/AUTH/NOT_FOUND/UNSUPPORTED/CLEARTEXT/PROTOCOL/默认 NETWORK）。
- 端到端验证（模拟器 Pura X + 宿主机探针，临时连接 `ProbeNAS`/`ProbeTLS` 已删除，探针已停止并清理）：
  - HTTP 正常上传（非限速）：`OneRepublic - Counting Stars.flac` 94,814,477 字节完整 `PUT_END` 1.54s，服务端返回 201，App 返回曲库并提示上传成功。
  - HTTP 限速取消（约 360KB/s）：Mustang cabriolet FLAC 161,280,586 字节传输中确认取消，服务端在 `3,997,696/161,280,586` 字节收到 `PUT_EOF`/`PUT_INCOMPLETE`（elapsed 11.42s）后不再增长；hilog 确认 RCP session 1 创建/关闭。
  - HTTPS 域名 SNI（TLS 探针要求 SNI，自签证书 SAN 含 `10.0.2.2.sslip.io`，`allowSelfSigned=true`）：连接探针日志 `server_hostname=10.0.2.2.sslip.io`；上线 `PUT_START host_header=10.0.2.2.sslip.io:18443`，Mustang cabriolet 161,280,586 字节完整 `PUT_END` 2.38s（201），App 提示“已上传 1 首”。
  - HTTPS 域名限速取消：同样 SNI/Host 正确，取消后服务端在 `3,801,088/161,280,586` 字节收到 `PUT_EOF`/`PUT_INCOMPLETE`（elapsed 10.94s）后不再增长。
  - 证书校验：关闭 `allowSelfSigned`（DB `allowSelfSigned=0`）时自签证书连接失败，日志 `2300060 Invalid SSL peer certificate`（`certificate verify failed`），按 TLS 错误处理，不进入上传。
  - 证据：`.ai/evidence/nas-upload-cancel-rcp.log`（HTTP 取消 + HTTPS 正常/取消服务端日志；`.log` 被 .gitignore 忽略，本地保留）。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 445 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 552 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 545, Failure: 0, Error: 0, Pass: 545`（RCP 错误码断言并入既有映射用例）。
- 人工验收项：真实公网域名 HTTPS（有效证书、反向代理/CDN SNI）上传与取消；真实 IP/自签 NAS 上传与取消；传输中进度条推进与失败提示 Toast；路由器/NAS 侧确认取消后流量停止；`rcp` 在各目标设备 capability 可用。
- 注意：当前 RCP 迁移改动尚未提交（按要求仅在实施前提交了 `2a0ae9a`）。

## 改进：NAS 上传流式文件、取消清理、重定向与重试（2026-12-17）

- P0 流式上传：`WebDavUploadService` 删除 `readSongBytes()` 整首 `ArrayBuffer` 读取，改为 `SongSourceService.openReadOnly` 得到 `fileIo.File`，`WebDavClient.putFile`/`WebDavRcpPut.putFile` 使用 `new rcp.UploadFromFile(file)` 直接流式上传并在请求头显式设置 `content-length`；文件句柄在 `putFile` settle 后由 service `finally` 关闭。`WebDavClient` 的旧 `put(ArrayBuffer)` 已移除。
- P1 取消清理：新增 `WebDavUploadCleanupRules.shouldCleanupCancelledPut(started, completed, scheduled)`；`WebDavRcpPut` 记录 `uploadStarted/uploadCompleted/cleanupScheduled/currentUrl`，仅当已开始发送、未收到并接受 2xx、且因取消失败时，异步 best-effort DELETE 远端目标（独立 session、不阻塞取消收尾，最多 3 次，间隔 300ms/1000ms/2500ms；2xx/404 视为结束，409/423/429/5xx/网络错误重试；正常完成绝不发 DELETE）。
- P1 重定向：新增 `WebDavRedirectRules`（`isFollowablePutRedirect` 仅 307/308、`resolveSameOriginRedirect` 支持绝对/根相对/相对/协议相对/查询 Location 并校验同源、拒绝跨源与非法 scheme、`MAX_WEBDAV_PUT_REDIRECTS=3`）；`WebDavRcpPut` 保持 `autoRedirect:false`，收到 307/308 时同源解析、`fileIo.lseek(fd,0)` 归零后重传，跨源/301/302/303/非法 Location 直接 `PROTOCOL` 错误，Authorization 不跨源。
- P1 自动重试：新增 `WebDavRetryRules`（`MAX_WEBDAV_UPLOAD_RETRIES=2`，仅 `NETWORK`/`TIMEOUT` 重试，退避 500ms/1500ms）；`WebDavUploadService` 每首歌曲 attempt 循环，每次重新打开文件、重试前回调 `onProgress(0, size)`、退避期间每 100ms 检查取消；`WebDavErrorMapping` 将 RCP `1007900055/1007900056`（发送/接收失败）归类为 `NETWORK` 以支持重试。
- 单测：新增 `WebDavUploadResilienceRules.test.ets`（清理判定、重试策略、重定向解析/跨源/302/307/308/非法 scheme）并注册到 `List.test.ets`；`WebDavErrorMapping.test.ets` 更新 RCP 发送/接收错误归类断言。
- 集成验证（模拟器 Pura X + 宿主机 HTTP/HTTPS 探针；临时连接 `ProbeNAS`/`ProbeTLS` 已删除、探针/证书/临时文件已清理）：
  - P0 HTTP 非限速 `UploadFromFile`：`Content-Length=94811477`、无 chunked，`PUT_END received=94811477`；限速上传期间 UI Progress 比例更新（约 0.0126）、161MB 流式上传回忆 native heap 约 70MB，未出现整首 ArrayBuffer 分配。
  - P0 限速取消：服务端在 `7,012,352/161,280,586` 字节 `PUT_EOF`/`PUT_INCOMPLETE` 后停止。
  - P1 取消清理：取消后服务端先返回 423（PUT 文件仍打开），重试 DELETE 在 `PUT_EOF` 后返回 204，目录内半成品被删除；正常成功上传（含重定向/重试成功）未产生 DELETE。
  - P1 重定向：同源 307 `/r307/<file>` → `/stored/<file>` 完整重传 94,811,477 字节并 `PUT_END`（2.89s）；跨源 307 与 302 均只有一次 `PUT_START`（未发出第二次请求、未转为 GET）。
  - P1 重试：探针首连中途断开（drained 131,072 字节）后，约 500ms 自动发起 attempt=2 并完整 `PUT_END` 94,811,477 字节（2.95s）。
  - P2 HTTPS 流式：TLS 探针要求 SNI，TLS 正常上传 `SNI=10.0.2.2.sslip.io`、`Host=10.0.2.2.sslip.io:18443`、`Content-Length=94811477`、`PUT_END received=94811477`（2.85s）；TLS 限速取消在 `1,835,008/161,280,586` 字节 `PUT_EOF` 后停止，清理 DELETE 最终 204 删除半成品。
  - 证据：`.ai/evidence/nas-upload-improvements.log`（摘要 + TLS 正常/取消清理日志 + HTTP 302 拒绝日志）。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 448 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 556 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 548, Failure: 0, Error: 0, Pass: 548`。
- 人工验收项（待真实环境确认）：真实公网域名 HTTPS（有效 CA 证书、反向代理/CDN SNI）上传与取消；真实 IP/自签 NAS 上传与取消；传输中进度条与失败 toast 人工确认；路由器/NAS 侧取消后无持续流量；不同设备 RCP capability 验证。
- 注意：本改进及上一轮 RCP 迁移改动仍未提交（实施前提交哈希仍为 `2a0ae9a`）。

## 新增功能：DLNA/UPnP MediaServer 浏览、播放与下载导入（2026-12-17）

- 范围与入口：按批准计划作为只读协议 `PROTOCOL_DLNA='dlna'` 接入现有 NAS 子系统，不改 schema；复用设置页 NAS 连接管理 + 曲库 NAS 标签的浏览/在线播放/下载导入；上传目标过滤掉 DLNA。
- 新增纯规则（`entry/src/main/ets/service/dlna/`）：
  - `DlnaXml.ets`：轻量 XML 解析器（本地名/命名空间前缀、属性、CDATA、注释、实体与数字实体解码、转义）。
  - `DlnaConnectionRules.ets`：`DlnaConnectionConfig`（存入 `WebDavConnection.protocolConfig`：udn/friendlyName/manufacturer/modelName/descriptionUrl/controlUrl/serviceType/eventUrl）、URL 解析与相对引用归一、设备描述 XML 解析（识别 ContentDirectory 服务）、草稿/连接构造、校验与 DLNA 副标题。
  - `DlnaPathRules.ets`：ObjectID ↔ 虚拟路径 `/oid/<encodeURIComponent(objectId)>`（根 ObjectID `0` ↔ `/`）、duration 解析、size 解析、URL 文件名提取。
  - `DlnaSoapRules.ets`：Browse SOAP 信封、SOAPACTION、Browse 响应模型。
  - `DlnaDidlRules.ets`：DIDL-Lite container/item 解析（仅目录与音频，过滤视频/图片；提取 dc:title/upnp:artist 或 dc:creator/upnp:album/res@size/res@duration/res@protocolInfo/upnp:albumArtURI、绝对化资源与封面 URL）与 SOAP Fault 解析。
  - `DlnaDiscoveryRules.ets`：SSDP M-SEARCH 构造（ST=MediaServer:1/ContentDirectory:1）、响应解析（仅 HTTP 200 + 合法 LOCATION）、候选建/合并去重（UDN 优先）。
  - `DlnaCatalogCache.ets`：按 connectionId+path 缓存条目的 resourceUrl/coverUrl 与目录显示名（上限 2000，删除连接时清理）。
- 服务与集成：
  - `DlnaDescriptionFetcher.ets`：HTTP GET 设备描述并按错误码映射为 `WebDavError`。
  - `DlnaDiscoveryService.ets`：`socket.constructMulticastSocketInstance()` 绑定随机 UDP 端口、3 轮发送 SSDP 搜索、5s 自动收尾、解析设备描述后合并候选；socket 不可用回调 unavailable。
  - `DlnaClient.ets`：SOAP Browse 分页列目录（100/页，最多 100 页）、BrowseMetadata 按 ObjectID 解析播放资源（浏览缓存优先）、`connect/list/download/streamSource/close`；HttpDownloader 复用下载流。
  - `WebDavClient` 按 protocol 分发到 `DlnaClient`（connect/list/download/streamSource 缓存回退/close），DLNA 上拒绝 putFile/createDirectory（UNSUPPORTED）；`WebDavConnectionRepository.streamSource` 对 DLNA 走异步 `DlnaClient.streamSource`；`WebDavDedup` DLNA 稳定键按 `dlna://<udn>`；`WebDavImportRules.sameWebDavEndpoint` 对 DLNA 比较 protocolConfig+name。
  - `WebDavConnectionController`：新增 DLNA 草稿解析（拉取描述→构造连接）、保存/测试连接分支；删除连接时清理缓存；`WebDavImportController.startAddDlna/startAddFromDlnaCandidate`。
  - UI：`WebDavConnectionFormView` 增加 DLNA 模式（名称 + 设备描述地址字段、说明、校验、复用测试/保存/错误展示）；`WebDavConnectionListView` 增加「扫描 DLNA 设备」按钮与弹出菜单 `DlnaDiscoveryMenu`（扫描态/空态/不可用/候选/手动输入地址）；`WebDavPath.webDavConnectionSubtitle` 显示 `DLNA · scheme://host:port`；`NasLibraryAdapter` 用 DIDL 标题/歌手/专辑/时长直接填充在线 Song 并避免再走 ID3 元数据，DLNA 虚拟路径目录显示目录名（如 `Music - 172.3 KB`）；`WebDavUploadRules` 增加 `isWebDavUploadConnection/filterWebDavUploadConnections`，`WebDavUploadController`、`IndexAssembly`、`SheetHostView` 上传入口统一过滤只读 DLNA 连接。
  - 新增文案：base + en_US 各 13 条 `dlna_*` 字符串资源。
- 真实 DLNA 服务器验收（rclone v1.76.1 @ http://192.168.3.14:8090/rootDesc.xml，模拟器 Pura X）：
  - 手动添加/编辑回填/测试连接「连接成功」/NAS 标签展示/根目录列目录（2 文件夹 + 3 音频）/Music 子目录（hello、second-tone）/在线播放（`[Audio] state=playing`，短曲自动切下一首）/「下载并导入」（`RDB saveSongs: 15 rows`，本地曲库 15 首）/上传目标仅显示 WebDAV PuraX-Test 均通过。
  - SSDP 扫描 UI 流程正常（5s 后空态）；宿主机 M-SEARCH 探针确认该 rclone 不回复 SSDP，故真实自动发现待支持 SSDP 的服务器验证；模拟器日志有非致命 `ssdp add membership skipped: Invalid argument`。
  - 证据：`.ai/evidence/dlna-20261217/dlna-verification.log` 与截图/日志（rootDesc.xml、browse-root-response.xml、关键界面截图、hilog）；`.ai/evidence/` 未跟踪、`.log` 被 .gitignore 忽略。
- 单测：新增 `DlnaRules.test.ets`（11 个用例：XML/实体/CDATA、URL 解析与相对引用、设备描述与连接构造、DIDL/非音频过滤/SOAP Fault、路径与时长解析、SOAP 信封/响应、SSDP 解析/候选合并、缓存与 WebDavClient DLNA 分发、上传过滤与按 UDN 去重）并注册 `List.test.ets`。
- 自动验证：`scripts/gate.ps1` exit 0（check arkts 459 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 568 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`Tests run: 559, Failure: 0, Error: 0, Pass: 559`。
- 注意：DLNA 改动尚未 git commit；模拟器保留 DLNA 连接 LENOVO-P3-DLNA 与导入的本地曲目 hello 供查看。
- 2026-12-17 调整：NAS 连接管理底部「扫描局域网」与「扫描 DLNA 设备」合并为单个「扫描局域网」按钮（`WebDavConnectionListView.ets`），弹出菜单 `WebDavDiscoveryMenu.ets` 同时展示 WebDAV(mDNS) 与 DLNA(SSDP) 两组发现结果与各自扫描/空/不可用状态，底部保留「手动输入 DLNA 地址」入口；删除 `DlnaDiscoveryMenu.ets`；`dlna_manual_add` 文案改为「手动输入 DLNA 地址」/「Enter DLNA address manually」；`scripts/gate.ps1` exit 0（arkts 458 files 0 errors，lint 0 errors，build SUCCESSFUL，encoding 567 files，invalidation/silent catch/V1-V2 全过），单测 559/559 通过；DLNA 新增/修改入口说明：设置→NAS连接管理→扫描局域网→弹窗底部「手动输入 DLNA 地址」或点选扫描到的 DLNA 候选；曲库 NAS 标签与列表的「添加连接」仍为 WebDAV 表单。
- 2026-12-17 调整（协议选择）：移除扫描弹窗「手动输入 DLNA 地址」行/事件/`dlna_manual_add` 资源，扫描弹窗只展示 WebDAV/DLNA 扫描结果；「添加连接」统一先进入协议选择（`WebDavImportView.CHOOSE_PROTOCOL` + 新增 `NasProtocolChooserView.ets`：WebDAV 连接 / DLNA 媒体服务器），再进入对应表单。`WebDavImportController` 新增 `startChooseProtocol(asRoot)`、`chooseProtocolWebDav()`、`chooseProtocolDlna()`；`open()` 的 startInForm 改为协议选择并保留 root 标志；`handleBack()` 支持 chooser 回列表/root 关闭面板；`WebDavImportSheet`/`SettingsNasSheet` chooser 标题显示「添加连接」；列表「添加连接」与曲库 NAS 标签「添加连接」/空态入口均覆盖；`dlna_discover_empty/unavailable` 文案改为引导通过「添加连接」手动输入地址。验证：`scripts/gate.ps1` exit 0（arkts 459 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 568 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，559/559；模拟器 Pura X 验证扫描弹窗无手动入口、设置列表与曲库 NAS 两处「添加连接」均先选协议，DLNA/WebDAV 表单可进入、返回与 root 关闭行为正常。证据：`.ai/evidence/dlna-20261217/add-connection-protocol.log` 与截图（scan-popup-no-manual-row、add-connection-protocol-chooser、protocol-dlna-form、protocol-webdav-form、library-nas-add-protocol-chooser-root、library-root-dlna-form）。尚未 git commit。
- 2026-12-17 微调（扫描 loading 位置）：按用户要求，loading 不放列表底部「扫描局域网」按钮，只在二级弹窗 `WebDavDiscoveryMenu` 标题「扫描局域网」文字旁显示单个 `LoadingProgress`（`scanning || dlnaScanning` 时）；WebDAV / DLNA 分组标题不再显示 loading，状态文字保留。`scripts/gate.ps1` exit 0（arkts 459 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 568 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 559/559；模拟器 Pura X 验证弹窗标题右侧单个 loading、分组无 loading、底部按钮无 loading（证据 `.ai/evidence/dlna-20261217/scan-popup-header-loading-only.jpeg`）。尚未 git commit。
- 2026-12-17 文案调整：`dlna_discover_empty` 中文改为「未发现 DLNA 设备，请通过「添加连接」手动连接」，英文改为「No DLNA devices found — connect manually via Add connection」；`scripts/gate.ps1` exit 0（check arkts 459 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 568 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 559/559。尚未 git commit。
- 2026-12-17 文案删除：移除 `NasProtocolChooserView.ets` 顶部「选择连接协议」提示行，并删除 base/en_US 中无引用的 `nas_protocol_choose_hint` 资源；协议选择界面仅保留 WebDAV/DLNA 两张卡片。`scripts/gate.ps1` exit 0（arkts 459 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 568 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 559/559。尚未 git commit。
- 2026-12-17 文案调整：`import_from_webdav` 与 `webdav_title` 由「新增NAS连接（WebDAV）」改为「连接到NAS」（英文 "Connect to NAS"）；`scripts/gate.ps1` exit 0（arkts 459 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 568 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 559/559。尚未 git commit。
- 2026-12-17 扫描弹窗调整：WebDAV 胶囊文字颜色统一为 `Theme.ACCENT`；新增 `DiscoveryOrderRules.ets`（`webdav:`/`dlna:` 顺序 key、`appendDiscoveryOrder`、`resolveDiscoveryOrder`）并新增 4 个单测注册到 `List.test.ets`；`WebDavConnectionListView.ets` 用 `@Local discoveryOrder` 记录两类扫描候选首次到达顺序（打开/停止扫描时清空），传给 `WebDavDiscoveryMenu`；`WebDavDiscoveryMenu.ets` 合并为单列表按到达先后混排 WebDAV/DLNA 行，胶囊固定显示「WebDAV」/「DLNA」（颜色均为 ACCENT），状态合并为 `nas_discover_scanning/empty/unavailable` 单条提示；删除 `dlna_scan_title`、`dlna/webdav_discover_scanning/empty/unavailable`、`webdav_discover_scheme_http/https` 资源，新增 `webdav_badge` 与 `nas_discover_*`。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 563/563。尚未 git commit。
- 2026-12-17 协议展示：`WebDavPath.webDavConnectionSubtitle` 的 WebDAV 分支加「WebDAV · 」前缀（如 `WebDAV · http://host:port/path`），与 DLNA 的「DLNA · 」副标题一致，NAS 连接管理条目及复用副标题的列表（NAS 根分组、上传目标）同步显示协议；更新 `WebDavPath.test.ets` 4 条断言。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 563/563。尚未 git commit。
- 2026-12-17 NAS 根卡片核对：确认 `NasLibraryAdapter.connectionGroups` 的 `group.subtitle` 复用 `webDavConnectionSubtitle`（WebDAV/DLNA 均带协议前缀），`SongListView.GroupItem` 在列表行与网格卡片均向 NAS 传递 `group.subtitle`；在 `NasLibraryAdapter.test.ets` 新增 `shows_protocol_prefix_in_connection_group_subtitles` 断言 WebDAV/DLNA 副标题前缀与按协议搜索；更新 `webDavConnectionSubtitle` 注释。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 564/564。尚未 git commit。
- 2026-12-17 背景模糊调整：`Background.ets` 深色分支将 `.blur(VisualLevel.backgroundBlur(), ...)` 与 `.scale(1.18)` 从 A/B 两张封面 Image 上移到两者共用的外层 Stack，模糊节点固定持续存在；切歌/封面变化仅交叉淡入内部图片透明度，结束清理透明旧层不再切换模糊，过渡期由两路独立全屏模糊变为单路；遮罩与浅色分支未变。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 564/564。尚未 git commit。
- 2026-12-17 标签高亮动画：`LibraryTabs.ets` 的 `TabLabel` 在 `fontColor`/`backgroundColor`/`border` 后加入 `.animation({ duration: TAB_HIGHLIGHT_ANIM_MS (200), curve: Theme.EASE })`，切页/点击标签时旧高亮淡出、新高亮淡入平滑过渡；按压缩放（显式 animateTo）、拖拽重排、NAS 宽度动画与滚动渐隐未改。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 564/564。尚未 git commit。
- 2026-12-17 标签高亮改为绿色层透明度淡入：`LibraryTabs.TabLabel` 改为 `Stack` 结构（外层固定 `CONTROL_BG` 底+描边+交互/按压缩放/无障碍；内层增加与前景文字同字号字重内边距的透明文字层，固定 `ACCENT` 背景仅动画 `opacity` 0↔1；前景 Text 仅保留字体样式、`fontColor` 过渡与 padding），避免 `CONTROL_BG`（白/透明白）与 `ACCENT` 绿之间 RGB 插值导致先泛白再变绿；原 `matchParentSize()` 在 SDK 中不存在，改用同尺寸透明文字层保证尺寸一致。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 564/564。尚未 git commit。
- 2026-12-17 上传到 NAS 根目录返回修复：歌曲更多/播放页「上传」目标页选 NAS 后不再关闭并重开面板，改为在 `UPLOAD_OPTIONS` 打开状态直接 `show(NAS_UPLOAD, UPLOAD_OPTIONS)` 并保留 `uploadMenuSongId`/cloud/NAS enabled 上下文；`WebDavUploadRules.canNasUploadBackToTargets` 判断根目录/浏览态/未上传；`NasUploadSheet` 头部返回与 `IndexSheetPresenter` 系统返回均通过 `SheetSession.backToUploadTargets()` 回到「上传」目标页并清理 `uploadSongIds`/`uploadTargetConnectionId`；`IndexAssembly.closeActionSheet` 仅在 `SONG_ACTIONS` 时关闭；`IndexSheetRouter` 在 `NAS_UPLOAD` 关闭时同时清理 `uploadMenuSongId`；管理栏多选（`uploadMenuSongId` 为空）保持既有内部连接列表/关闭逻辑。新增 `WebDavUploadRules` 纯规则用例与 `SheetSession` 返回用例。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 566/566。尚未 git commit。
- 2026-12-17 上传目标页 DLNA 展示：`SheetHostView` 向 `UploadTargetSheet` 传入全部 `nasImporter.connections`（不再先过滤）；`UploadTargetSheet` 按 `isWebDavUploadConnection` 区分，DLNA 行置灰、不可点击、无箭头，行尾显示「只读，不支持上传」提示（新增 `nas_upload_readonly_hint` 中英文资源，无障碍状态用同文案）；WebDAV 行与云行行为不变；`WebDavUploadController`/`NasUploadSheet` 仍仅接受可写连接。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 566/566。尚未 git commit。
- 2026-12-17 NAS 连接管理图标背景：`WebDavConnectionListView.ConnectionRow` 将左侧 `externaldrive-3` 图标包裹为 `Theme.ROW_COVER`（48vp）圆形底、`Theme.WHITE_08` 背景、图标 22 居中、细描边并隐藏图标无障碍，与 `SongRow`/`CollectionRow` 连接图标样式一致；行高与编辑/删除按钮不变。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 566/566。尚未 git commit。
- 2026-12-17 上传目标页 DLNA 提示改为 Toast：移除 `UploadTargetSheet` DLNA 行尾「只读，不支持上传」文字并恢复行尾箭头（保持置灰）；`UploadTargetSheet` 新增 `onToast` 事件，点击 DLNA 行通过 `SheetHostView.onToast(..., TOAST_DEFAULT_MS)` 弹出「DLNA连接不支持上传」；读屏状态描述改用新文案；删除 `nas_upload_readonly_hint` 资源，新增 `nas_upload_dlna_unsupported`（en_US "DLNA connections do not support upload"）。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 566/566。尚未 git commit。
- 2026-12-17 上传目标页 NAS 行标题前缀：`UploadTargetSheet` 的 NAS 连接行标题（含 WebDAV/DLNA）及无障碍文本改为 `nas_upload_to_target` 模板「上传到 %s」（en_US "Upload to %s"），显示为「上传到 <连接名>」。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 566/566。尚未 git commit。
- 2026-12-17 取消连接管理图标圆形背景：`WebDavConnectionListView.ConnectionRow` 还原为裸 `Icon({ name: 'externaldrive-3', iconSize: 22, color: Theme.TEXT_2 })`，其他布局与页面样式不变。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；单测 566/566。尚未 git commit。
- 2026-12-17 防止 NAS 连接跨设备数量不一致：`nasconnections` 新增显式 `deleted` 列（本地 schema v9，`sync_schema.json` version 21），迁移回填旧行 deleted=0；删除改为写 `deleted=1` 墓碑（`buildDeletedConnection`，同时清空 host 兼容旧版本）；`WebDavConnectionStore` 取消按列表差集物理删除，改为 `upsert` + `markDeleted`；`WebDavConnectionRepository` 保存/删除返回数据库最新列表、不再在 `hasNasConnectionTable` 前提前 return、`pullFromCloud` 先初始化；`PlayerViewModel` 启动时异步补同步 NAS 表。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 570 files 0 U+FFFD；schema sync 8 tables aligned；invalidation/silent catch/V1-V2 全过）；单测 567/567。尚未 git commit，也尚未部署到两台设备验证迁移。
- 2026-12-17 修复 NAS 连接管理页副标题过早截断：`WebDavConnectionListView.ConnectionRow` 的标题与副标题 `Text` 添加 `.width('100%')`，按列实际可用宽度单行省略。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 NAS 连接管理页空状态垂直居中：`WebDavConnectionListView` 使用全高 `Stack({ alignContent: Alignment.Center })` 包裹 `ListSurface`，空连接时叠加 `EmptyStateView(fill: false)`（外层 `Column` `hitTestBehavior(HitTestMode.None)` 保留下拉刷新），移除 List 内空态 ListItem。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 修复 NAS 连接管理页副标题宽度过窄：`WebDavConnectionListView.ConnectionRow` 标题/副标题改为 `MediaRow` 同款结构——外层 `Column.layoutWeight(1)`，每个文本用 `Row().width('100%')` 包裹、内部 `Text.layoutWeight(1) + maxLines(1) + Ellipsis`，移除 `Text.width('100%')`。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 NAS 连接管理页「添加连接」改二级悬浮协议菜单：新增 `NasProtocolMenu.ets`（296vp 悬浮菜单，WebDAV/DLNA 两项，复用 `nas_protocol_*` 资源）；`WebDavConnectionListView` 底部「添加连接」绑定 `bindPopup`（与扫描局域网同风格、互斥、`aboutToDisappear` 复位），点选后直接进入对应表单；`WebDavImportController.chooseProtocolWebDav/Dlna` 允许从 `LIST` 或 `CHOOSE_PROTOCOL` 进入。曲库 NAS 根入口的 `CHOOSE_PROTOCOL` 页保持不变。`scripts/gate.ps1` exit 0（arkts 461 files 0 errors；build SUCCESSFUL；encoding 571 files 0 U+FFFD；schema 8 tables aligned；invalidation/silent catch/V1-V2 全过）；单测 567/567。尚未 git commit。
- 2026-12-17 清理副标题历史临时布局并改为单行裁剪（取代前两条副标题布局记录）：`WebDavConnectionListView.ConnectionRow` 移除前几轮添加的 `Row().width('100%')` 包装、`Text.layoutWeight(1)` 与 `Text.width('100%')`，恢复 `Column({ space: 3 })` 内直接放标题/副标题 `Text`；标题保持 `TextOverflow.Ellipsis`，副标题改为 `TextOverflow.Clip`（单行、12fp、固定 72vp 行高、不显示省略号，按列宽尽量显示）；其他功能不变。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 副标题改为跑马灯：`WebDavConnectionListView.ConnectionRow` 副标题 `Text` 设置 `.width('100%')`、`.maxLines(1)`、`.textOverflow({ overflow: TextOverflow.MARQUEE })` 与 `.marqueeOptions({ start: true, step: 2, loop: -1, fromStart: true })`，超长时循环滚动显示完整 URL，短文本保持静止；标题仍 Ellipsis，行高固定 72vp。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 协议选择改半模态菜单并收纳扫描局域网：`WebDavConnectionListView` 移除底部「扫描局域网」按钮与两处 `bindPopup`，点击「添加连接」显示页内底部半模态面板（`SheetScaffold` 标题/关闭 + 遮罩 + 圆角 `CARD_SOLID` 面板）；`NasProtocolMenu.ets` 改为全宽内容，依次 WebDAV、DLNA、扫描局域网（`search` 图标 `ACCENT` 样式项）；点击扫描局域网在协议面板上方以居中悬浮页展示 `WebDavDiscoveryMenu`（遮罩+圆角卡片，选设备后关闭两层并进入预填表单，关扫描回到协议面板）；`nas_protocol_dlna_desc` 中英文改为「只读，支持在线播放与下载」/ "Read-only; supports online playback and download"。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 添加连接页改回与 NAS连接管理同款半模态页：`WebDavConnectionListView` 移除页内协议半模态/扫描叠加层、发现服务与 `protocolChooserVisible`/`discoveryVisible` 等状态，底部仅保留「添加连接」并调用 `controller.startChooseProtocol()`，恢复纯列表布局；删除 `NasProtocolMenu.ets`；`WebDavImportController.chooseProtocolWebDav/Dlna` 恢复仅允许 `CHOOSE_PROTOCOL`；`NasProtocolChooserView` 在 WebDAV、DLNA（文案已更新）之后新增「扫描局域网」卡片，并迁入发现服务生命周期、候选排序合并与居中悬浮扫描页（遮罩+圆角卡片复用 `WebDavDiscoveryMenu`，选中设备关闭扫描并进入预填表单）。`scripts/gate.ps1` exit 0（arkts 460 files 0 errors；encoding 570 files 0 U+FFFD；invalidation 460 files 0 violation；build SUCCESSFUL；schema 8 tables aligned；silent catch/V1-V2 通过）；单测 567/567。尚未 git commit。
- 2026-12-17 添加连接页元素置顶：`NasProtocolChooserView` 根 `Stack()` 改为 `Stack({ alignContent: Alignment.TopStart })`，避免协议卡片与扫描入口在全高 Stack 中垂直居中。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 添加连接表单返回回协议选择页：`WebDavImportCore` 新增 `returnToProtocolChooser`；`chooseProtocolWebDav/Dlna`、`startAddFromDiscovery`、`startAddFromDlnaCandidate` 设置 true 并保留 `formAsRoot`；`handleBack()` FORM 分支优先 `returnToChooserFromForm()` 回 `CHOOSE_PROTOCOL` 并清空表单状态，协议页再返回才回列表/关闭；`startEdit`、`startAdd/startAddDlna`、`open`/`cancel`/`resetBrowsing`、`saveConnection` 成功路径清理标记。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 重塑扫描局域网悬浮结果页：`WebDavDiscoveryMenu` 改为完整悬浮面板（宽 100%、maxWidth 420、圆角 20、`CARD_SOLID` 阴影；头部 search 图标+标题+说明+关闭按钮；扫描中 Hero 图标圆环+提示；结果摘要显示「已发现 %s 台设备」；结果列表最高 300vp 滚动、圆底图标/名称地址/协议胶囊/chevron/分隔线；空态与不可用态带优化说明；底部按 `scanActive` 显示「停止搜索/重新扫描」）；`NasProtocolChooserView` 拆分 `resetDiscoveryResults`/`beginDiscoveryScan`/`rescanDiscovery`/`haltDiscoveryScan`（停止保留结果、重扫清空重启），调整 overlay 只负责遮罩与居中；新增中英文 `nas_discover_hint`、`nas_discover_empty_hint`、`nas_discover_rescan`、`nas_discover_found_count` 并更新 `nas_discover_empty`/`nas_discover_unavailable`。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 删除扫描入口并在添加连接页内嵌自动扫描结果：`NasProtocolChooserView` 移除 `ScanCard`、`discoveryVisible`、`DiscoveryOverlay`、`openDiscovery`/`closeDiscovery`，`aboutToAppear` 创建服务后立即 `beginDiscoveryScan()` 自动扫描，pick 前停止并清理，根布局改为 `Scroll`（协议卡片 + 内嵌 `WebDavDiscoveryMenu`，整页滚动）；`WebDavDiscoveryMenu` 改为内嵌「局域网设备」卡片（无关闭按钮/无内层 Scroll/无阴影悬浮样式，匹配协议卡片 `WHITE_045`+STROKE 外观，标题 `nas_discover_section_title`，保留扫描状态/结果列表/空态与停止/重新扫描按钮）；新增中英文 `nas_discover_section_title`（局域网设备 / LAN devices）。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 扫描无结果时隐藏空态内容区：`WebDavDiscoveryMenu` 移除 `ScanHero`/`EmptyState` builders 与 `allUnavailable()`，`build()` 仅在 `!emptyResult()` 时渲染结果摘要与候选列表；无结果（扫描中/无设备/不可用）只显示头部「局域网设备」与底部「停止搜索/重新扫描」按钮，不再显示放大镜及下方状态/提示文字。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 扫描设备副标题跑马灯与搜索图标：`WebDavDiscoveryMenu.DiscoveryRow` 的 endpoint 副标题改为 `TextOverflow.MARQUEE` + `marqueeOptions({ start:true, step:2, loop:-1, fromStart:true })`；Header 圆底与 FooterButton 的搜索 Icon 替换为 `SymbolGlyph($r('sys.symbol.AI_search'))`（保持原尺寸/ACCENT）。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 添加连接页置顶修复：`NasProtocolChooserView` 根 `Scroll` 增加 `.align(Alignment.Top)`，避免 Scroll 高度受限且内容较少时默认垂直居中。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 修复 DLNA 在线元数据提取：`NasLibraryAdapter.rebuildSongs` 移除“DIDL 已有 title/artist/album/duration 即加入 `metadataAttempted`”判断块，让 DLNA 条目进入现有在线元数据队列（DLNA 资源 URL → AVMetadataExtractor/嵌入标签与内嵌封面；缓存命中路径仍跳过重复请求，失败仍由 onFailed 标记 attempted）；`NasLibraryAdapter.test.ets` 新增 `requests_metadata_for_dlna_entries_with_didl_metadata`。`scripts/gate.ps1` exit 0；单测 568/568。尚未 git commit。
- 2026-12-17 禁用 NAS 在线歌曲联网封面：`WebDavOnlineMetadataController` 移除 `OnlineCoverSearchTask`、cover 队列字段/清理、`enqueueCoverSearch`/`pumpCoverSearch`/`searchCover` 与 `CoverService`/`OnlineCoverSearchPolicy` import，保留内嵌封面提取；`CoverController.ensureCover` 在已有本地 coverPath 命中检查后对 `song.onlineOnly` 直接返回 false（本地/云歌曲联网封面逻辑与 `coverCollectionName` 保持不变）；删除 `OnlineCoverSearchPolicy.ets`、`OnlineCoverSearchPolicy.test.ets` 及 `List.test.ets` 引用。`scripts/gate.ps1` exit 0（arkts 459 files 0 errors；encoding 568 files 0 U+FFFD；invalidation 459 files 0 violation；build SUCCESSFUL；schema 8 tables aligned）；单测 563/563。尚未 git commit。
- 2026-12-17 局域网设备图标与停止按钮符号：`WebDavDiscoveryMenu` FooterButton 增加 `symbol: Resource` 参数，扫描中「停止搜索」使用 `$r('sys.symbol.pause')`，非扫描「重新扫描」继续使用 `$r('sys.symbol.AI_search')`；Header 图标改为协议卡片同款配色尺寸（44vp 圆底 `Theme.WHITE_05`、24vp 图标 `Theme.TEXT_2`，符号仍 AI_search）。`scripts/gate.ps1` exit 0；单测 563/563。尚未 git commit。
- 2026-12-17 取消局域网设备结果列表行间分割线：`WebDavDiscoveryMenu.CandidateList` 移除每行后的 `Divider`，仅保留外层圆角列表卡容器。`scripts/gate.ps1` exit 0；单测 563/563。尚未 git commit。
- 2026-12-17 上传到 NAS 认证失败登录框与取消半模态：新增 `WebDavAuthPromptController` 接口，`WebDavImportController` 与 `WebDavUploadController` 实现，`WebDavLoginPrompt` 统一接口；`WebDavUploadService` 增加 `authFailedIndex` 遇 AUTH 中止批次（不重试、不记 failed），`WebDavUploadController` 在选连接/加载目录/新建文件夹/上传批次 AUTH 时弹出登录框，提交新账号密码保存后重连并重试对应操作（上传从失败歌曲继续，`remainingUploadSongs`/`uploadExistingNames` 计算剩余与占用文件名），取消上传恢复按取消结束；`WebDavUploadHost.dismissUploadPanel` 在 AUTH 时关闭 `NAS_UPLOAD` 半模态，`releasePanel` 在 `authPromptVisible` 时保留登录框与恢复状态，非恢复/完成后 `clearDetachedSession` 清理；`Index.ets` 根层渲染上传登录框并优先处理返回手势；新增 `WebDavUploadAuthRules.test.ets` 与 `WebDavUploadBack` releasePanel 保留状态用例。`scripts/gate.ps1` exit 0；单测 566/566。尚未 git commit。
- 2026-12-17 指定上传目标先预检避免半模态闪现：`WebDavUploadController` 增加 `PREFLIGHT_CONNECTION`、pendingPanel 字段与 `preflightTarget(songIds, connectionId)`（加载连接、读密码、`WebDavClient.connect()` 验证；AUTH 仅 `showAuthPrompt(PREFLIGHT_CONNECTION)`，非 AUTH 返回 true）；`WebDavUploadHost` 增加 `showUploadPanel(songIds, connectionId)`，登录成功 PREFLIGHT 分支关闭临时 client、清理提示后调用 host 打开上传半模态；`IndexAssembly.openNasUpload` 拆出 `showNasUploadSheet`，指定 `connectionId` 时先带序号预检成功再 `requestShowSheet`，host 实现 `showUploadPanel`；`WebDavUploadBack.test` host stub 同步并新增 `preflight_returns_true_without_context`。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 上传菜单点击 NAS 认证失败时关闭上传菜单：`IndexAssembly.dismissUploadPanel` 同时关闭 `NAS_UPLOAD` 或 `UPLOAD_OPTIONS`；`openNasUpload` 预检前保存 `pendingNasUploadParent` 与上传菜单快照（`uploadMenuSongId/cloudEnabled/nasEnabled`）；`showNasUploadSheet` 增加 `parentOverride` 参数并在 `parent=UPLOAD_OPTIONS` 时恢复快照，`showUploadPanel` 用保存 parent 打开 NAS_UPLOAD，使登录框出现时上传目标菜单已关闭、登录后仍可返回目标页。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 正在播放定位按钮显隐动画：`LibraryConstants` 新增 `LOCATE_APPEAR_MS=180/LOCATE_DISAPPEAR_MS=140/LOCATE_APPEAR_SCALE=0.8/LOCATE_DISAPPEAR_SCALE=0.86`；`Index.ets` 为条件渲染的 `LibraryLocateButton` 添加 `TransitionEffect.asymmetric`（入场 OPACITY+scale(0.8) 180ms、出场 OPACITY+scale(0.86) 140ms，`Theme.EASE`），不改内部拖动/点击/失败图标逻辑。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 修复定位按钮不显示并改为组件内显隐动画：上一版外部 `.transition` 与组件内部 `.scale/.opacity/.visibility` 冲突导致按钮不显示；`Index.ets` 改为始终渲染 `LibraryLocateButton` 并传 `visible: canShowLocateButton()`，移除条件挂载与 `.transition`；`LibraryLocateButton` 新增 `@Param visible`、`@Local appearProgress/appearScale`、`aboutToAppear` 初始化与 `@Monitor('visible')` `animateTo`（出现 0.8→1 180ms，消失 →0.86 140ms），并合并到原有 scale/opacity/visibility/hitTest 属性中。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 定位按钮动画时长改为 250ms：`LibraryConstants.LOCATE_APPEAR_MS` 与 `LOCATE_DISAPPEAR_MS` 均由原值改为 250ms（缩放与 `Theme.EASE` 不变）。`scripts/gate.ps1` exit 0；单测 567/567。尚未 git commit。
- 2026-12-17 DLNA 歌曲信息路径转义显示：`DlnaPathRules` 新增 `dlnaEscapedObjectSegment`/`dlnaEscapedRemotePath`/`dlnaEscapedFileName`（objectId 解码后单次 URL 转义）；`SheetHostView` 通过 `remoteConnectionId` 判断 DLNA 连接并传 `dlnaConnection` 给 `SongInfoSheet`；`SongInfoSheet` 对 DLNA 歌曲文件名与远端路径均显示转义后的 `/oid/<encoded>` 与编码段（不解码），其他歌曲不变；`DlnaRules.test` 新增 `keeps_dlna_song_info_paths_url_escaped`。`scripts/gate.ps1` exit 0；单测 568/568。尚未 git commit。
- 2026-12-17 DLNA 歌曲信息路径改为完全解码可读：`DlnaPathRules` 移除 `dlnaEscaped*`，新增 `dlnaDecodedObjectPath/dlnaDisplayFileName/dlnaDisplayRemotePath`（最多 5 轮 `decodeUriComponentSafe` 去除多层编码，远端路径去前导斜杠后放在 `/oid/` 后）；`SongInfoSheet` 改用解码后的文件名与远端路径（如 `銀の龍の背に乗って.flac`、`/oid/銀の龍の背に乗って.flac`）；`DlnaRules.test` 用例更新为 `decodes_dlna_song_info_paths_for_display`；实际 `sourcePath`/`objectIdForPath` 解析未改。`scripts/gate.ps1` exit 0；单测 568/568。尚未 git commit。
- 2026-12-17 DLNA objectId `+` 空格解码：`DlnaPathRules.dlnaDecodedObjectPath` 改为先撤销虚拟路径编码，若仍含 `%` 则首次按 query 规则将 `+` 替换为 `%20` 后解码，后续多层仅普通解码以保留 `%2B` 字面加号；原始可读 objectId 不做 `+` 替换；`DlnaRules.test` 补充 `+` 空格、`%2B` 字面加号、原始空格 objectId 断言。`scripts/gate.ps1` exit 0；单测 568/568。尚未 git commit。
- 2026-12-18 NAS 上传/下载静默进度通知：新增 `service/NasTransferRules.ets`（`NasTransferKind`/`NasTransferResult`、`nasUploadCompletedCount`、`resolveNasUploadResult`、`resolveNasDownloadResult`）与 `service/NasTransferNotificationService.ets`（`CONTENT_INFORMATION` 静默渠道、上传 ID 3001 / 下载 ID 3002、独立通道会话令牌、200ms 节流、完成 2.5s 后自动取消）；`WebDavUploadController` 在 `runUploadBatch` 开始/逐首完成/结束（含认证失败目标缺失）推送通知，`cancelUpload`/`cancelAuthPrompt`/`submitAuthPrompt` 空批次/`open`/`dispose` 清理，`startUpload` 触发 `ensureNotificationPermission`；`WebDavDownloadService` 新增 `onEntryDone` 回调，`WebDavDownloadController` 下载阶段推送进度/结果，下载完成进入导入前取消 NAS 通知由「导入音乐」通知接管，取消/无来源/异常路径收尾；`PlayerViewModel.ensureNotificationPermission` 公开并加并发去重（`notificationPermissionPending`），`initPlatformServices`/`release` 初始化与 `cancelAll`；`WebDavUploadHost`/`WebDavImportHost` 增加 `ensureNotificationPermission` 并在 `IndexAssembly`/`LibraryHosts` 接线；base+en_US 新增 8 条 `nas_transfer_*` 文案，更新 `notification_permission_message`/`notification_management_hint`，`Toast提示文案清单.md` 同步；新增 `NasTransferRules.test.ets` 3 条并注册 `List.test.ets`，`WebDavUploadBack.test.ets` host 桩补字段。验证：`scripts/gate.ps1` exit 0（check arkts 462 files 0 errors；lint incremental Errors 0；build SUCCESSFUL；encoding 573 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量 lint 30 issues / Errors 0 / 改动与新增文件 0 命中；`hvigorw ... test` exit 0，`test_result.txt` Tests run: 571, Failure: 0, Error: 0, Pass: 571（`nas_transfer_rules` 3 条 Success）。未做 UI/模拟器验收（需人工验证通知栏进度/完成/导入接管/权限弹窗）；尚未 git commit。
- 2026-12-18 修复 NAS 上传取消残留残缺文件：上传改为同目录临时文件 `.nightsea-upload-<seed>.part` PUT 成功后经 WebDAV `MOVE`（`Destination` + `Overwrite: F`，`http` customMethod，`WebDavClient.moveFile`）原子改名为最终文件名，每次重试使用独立临时名；`WebDavUploadRules.webDavUploadTempName` 清洗/截断种子；`WebDavUploadCleanupRules` 新增 `WebDavCleanupOutcome`/`shouldCleanupPut`/`cleanupDeleteDelayMs`/`cleanupDeleteOutcome`（`MAX_CLEANUP_DELETE_ATTEMPTS=6`、`CLEANUP_CONFIRM_DELAY_MS=800`）；新增 `WebDavRemoteCleanup.scheduleWebDavDeleteUrl` 异步 best-effort DELETE（延迟 300/1000/2500/5000ms 重试，2xx/404 后再确认删除一次，409/423/429/5xx/网络错误重试，其余停止）；`WebDavRcpPut.cancel()` 直接调度清理、任意失败路径清理未完成 PUT（取消时即使已收到 2xx 也清理临时文件）；`WebDavUploadService` 在 MOVE 失败/PUT 后取消时调用 `WebDavClient.scheduleDeleteRemoteFile` 清理临时文件；`WebDavUploadResilienceRules.test.ets`/`WebDavUploadRules.test.ets` 更新与新增用例。验证：`scripts/gate.ps1` exit 0（check arkts 463 files 0 errors；lint incremental Errors 0；build SUCCESSFUL；encoding 574 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；`hvigorw ... test` exit 0，`test_result.txt` Tests run: 573, Failure: 0, Error: 0, Pass: 573（新增 2 条 Success）。未做真机/模拟器上传取消验证（需人工用真实 NAS 验证取消后目标目录无残缺文件、正常上传可 MOVE 成功）；尚未 git commit。
- 2026-12-18 NAS 清理 403 暂态占用重试与 MOVE 短重试（真机复测通过）：Mate 80 Pro 日志显示取消后约 0.4~0.5s 的首次 DELETE 被 NAS 返回 `403`（文件仍被占用/释放中，释放耗时约 1~1.5s；旧规则将 403 判为 STOP 导致 `.part` 残留），且本地探针返回的是 423 所以此前未暴露；`WebDavUploadCleanupRules.cleanupDeleteOutcome` 将 `403` 改为 `RETRY`；`WebDavRetryRules` 新增 `MAX_WEBDAV_MOVE_RETRIES=2`/`isRetryableWebDavMoveStatus`（403/409/423/429/≥500）/`webDavMoveRetryDelayMs`（300/1000ms），`WebDavClient.moveFile` 接入重试循环并打印 `move retry/failed: http <status>` 日志，`cancel()`/关闭仍立即中止；`WebDavUploadResilienceRules.test.ets` 更新 403 断言并新增 `retries_transient_move_occupied_statuses`。自动验证：`scripts/gate.ps1` exit 0（arkts 463 files 0 errors；lint incremental Errors 0；build SUCCESSFUL；encoding 574 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 574/574（Failure 0 / Error 0）。真机复测（Mate 80 Pro，新构建）：01:08:19.546 `cleanup delete scheduled (put)` → 01:08:20.041 `status=403 outcome=1 (put)` → 01:08:21.107 `status=204 outcome=0 (put)`（约 1.56s 的 DELETE 成功）→ 01:08:21.971 `status=404 outcome=0` + `cleanup delete confirmed (put)`；用户确认取消后 NAS 无残余 `.part`；日志无 `move failed`。尚未 git commit。
- 2026-12-18 清理 NAS 上传排查用冗余日志：`WebDavRemoteCleanup` 删除 `cleanup delete scheduled`/逐次 `status=... outcome=...`/`cleanup delete confirmed`/逐次 `cleanup delete error` 日志，`deleteOnce` 返回 `{outcome,status}`，仅在 `cleanup delete stopped status=<status> (<tag>)`、`cleanup delete exhausted status=<lastStatus> (<tag>)`、外层 `cleanup delete failed` 保留失败 warn；`WebDavClient.moveFile` 删除 `move retry` 诊断日志，保留 `move failed` 两处 warn；行为不变。验证：`scripts/gate.ps1` exit 0（arkts 463 files 0 errors；lint incremental Errors 0；build SUCCESSFUL；encoding 574 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 574/574（Failure 0 / Error 0）；已重新安装到 Mate 80 Pro（smoke PASS）。尚未 git commit。
- 2026-12-18 歌词翻译支持：`model/Lyrics.ets` 新增 `LyricsLine.translation` / `Lyrics.hasTranslation`、`[translation]` 分节合并/剥离/检测、`parseLrc` 译文按时间戳配对（行数相同按序兜底）、`lyricLineWithTranslation`；`LyricsApi`/`QqLyricsApi` 分别解析网易云 `tlyric.lyric` 与 QQ `trans`，`LyricsService` 命中后合并进歌词内容（缓存/云同步/在线内存/偏移/导入自动携带，另存为 `.lrc` 剥离译文段）；`LyricsRules`/`LyricsTimelinePresenter` 输出原文/当前译文/卡片第二行与含译文的 `buildStandardLrc`，`PlaybackSessionBinder` 将 `singleLyricText` 合并为「原文\n译文」（`lyric` 附带同时间戳译文行）、卡片第二行在开启且有译文时显示译文；`PlayerViewModel` 新增 `@Trace lyricsTranslationEnabled`（偏好 key `lyricsTranslationEnabled`，默认开）并在切换时 `refreshTranslationDisplay`，来源签名追加译文位；`LyricLineView` 双行渲染并直接读 VM 开关，`LyricsPage` 切换后重新居中；`SongActionSheet` 歌词菜单新增「显示翻译」开关（无译文置灰不可操作）、`sourceLabel` 动态给当前来源（网易云/QQ）追加「（译）」，`SongInfoPresenter` 歌词来源值同步追加；base+en_US 新增 `lyrics_translation`/`lyrics_translation_badge`。验证：`devecocli build` exit 0；`devecocli check arkts` 463 files 0 errors；`scripts/gate.ps1` exit 0（lint Errors 0；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 586/586（Failure 0 / Error 0，新增 12 条：歌词译文解析/合并/配对 7、输出规则 2、接口译文解析 2、presenter 译文输出 1）。未做 UI/真机验收（需人工验证歌词页双行、开关置灰/持久化、来源「（译）」、桌面歌词/播控中心换行、卡片第二行与另存为 `.lrc`）；尚未 git commit。
- 2026-12-18 修复歌词来源“（译）”不实时刷新 + 翻译开关标注实验功能：根因为 `SongActionSheet.LyricsSourceItem` 把 `this.sourceLabel(...)` 结果作为 `@Builder` 按值参数传入，状态变化后 `Text(label)` 更新闭包不依赖 `lyricsTranslationAvailable`/`activeLyricsSource`，仅重进子菜单重建分支才重算；改为 `LyricsSourceItem(iconName, labelKey, source, danger)` 并在 builder 体内 `Text(this.sourceLabel(labelKey, source))`，6 个来源调用点改传资源 key（`choose_local_lyrics`/`source_cloud_sync`/`source_netease`/`source_qq`/`source_lrclib`/`clear`），`sourceLabel` 先判来源再读状态；歌词菜单“显示翻译”改为内层 `Row({ space: 4 })` + 小号 `Theme.TEXT_3` 标注 `$r('app.string.lyrics_translation_experimental')`，base 新增“（实验功能）”、en_US 新增“(Experimental)”。验证：`devecocli build` exit 0（CompileArkTS 完成、资源含新 key）；`devecocli check arkts` 463 files 0 errors；`devecocli check lint --incremental` Issues 20 / Errors 0（均既有 warning/suggestion）。未做 UI/真机验收（需人工验证：拉取歌词后停留歌词来源子菜单即出现“（译）”、切换来源徽标移动、开关旁显示“显示翻译 （实验功能）”且不可用时一起置灰）；尚未 git commit。
- 2026-12-18 新增罗马音歌词支持：`model/Lyrics.ets` 泛化分节为多标记（`[translation]`/`[romaji]`），新增 `LyricsLine.romaji` / `Lyrics.hasRomaji`、`mergeLyricsRomaji`、`stripLyricsRomaji`、`stripLyricsAuxSections`、`hasLyricsRomaji`、`lyricLineWithAux`（原文→罗马音→译文拼接），分节解析/配对助手按 target 泛化；`LyricsApi.buildLyricUrl` 加 `rv=-1` 并解析 `romalrc.lyric`，`QqLyricsApi` 解析 `roma`，`LyricsService` 合并译文与罗马音；`LyricsRules` 新增 `buildStandardLrc(lines, includeTranslation, includeRomaji)`（原文→罗马音→译文同时间戳行）、`romajiAt`、卡片第二行优先级（译文→罗马音→下一句原文）；`LyricsTimelinePresenter`/`AudioService`/`PlaybackSessionBinder` 增加 `romaji` 透传，`singleLyricText` 用 `lyricLineWithAux`；`PlayerViewModel` 新增 `@Trace lyricsRomajiEnabled`（偏好键 `lyricsRomajiEnabled`，默认开）与 `setLyricsRomajiEnabled`，来源签名追加罗马音位 `:${translated?1:0}:${romanized?1:0}`，`LyricsController.refreshTranslationDisplay` 更名 `refreshLyricsDisplay`，`ensureLyricsForSave` 改用 `stripLyricsAuxSections`；`LyricLineView` 按原文→罗马音→译文三行渲染，`LyricsPage` key 含 romaji 并监听 `vm.lyricsRomajiEnabled` 重新居中；`SongActionSheet` 新增“显示罗马音（实验功能）”独立开关行（无罗马音置灰）、`sourceLabel` 按可用性追加“（译）（音）”、`syncLyricsAnnotationState` 同时算两开关；`SongInfoPresenter` 同步追加两徽标；`lyrics_translation_experimental` 重命名为通用 `lyrics_experimental`，base/en_US 新增 `lyrics_romaji`/`lyrics_romaji_badge`。验证：clean 后 `devecocli build` exit 0（CompileArkTS 1m20s 完成，ResourceTable 含新 key）；`scripts/gate.ps1` exit 0（arkts 463 files 0 errors；lint Errors 0；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 598/598（Failure 0 / Error 0，新增 12 条：罗马音分节/解析/规则/Api/呈现器）。未做 UI/真机验收（需人工验证：日/韩文歌拉取后出现罗马音、来源行“（译）（音）”、两开关置灰/持久化、歌词页三行顺序、桌面歌词/播控中心多行与卡片第二行、另存为 `.lrc` 仅原文）；QQ `roma` 字段与系统多行渲染需真机确认；尚未 git commit。
- 2026-12-18 修复关闭“同时播放”后后台被其他应用打断不续播：根因为 `AudioService` 在系统 `audioInterrupt` PAUSE 后 `player.pause()` → `stateChange('paused')` 无条件 `stopBackgroundTask()`，后台失去 `AUDIO_PLAYBACK` 长时任务被冻结/挂起，收不到其他应用停止后的 `INTERRUPT_HINT_RESUME`；同时 RESUME 早于 paused 落地时会被丢弃，且 `play/load/loadOnline/stop/setDisplaySong` 不清理等待状态。新增 `service/audio/AudioInterruptRules.ets` 纯状态机（`InterruptWaitPhase.NONE/AWAIT_RESUME/RESUME_PENDING`、`InterruptHintKind`、`InterruptAction`、`InterruptDecision`、`decideOnInterruptHint`/`decideOnPlayerPaused`）；`AudioService` 以 `interruptPhase` 取代 `interruptedBySystem`：打断等待期间 paused 回调保留长时任务，RESUME 先到时等 paused 回调再 `startPlayer` 续播，STOP/用户暂停/切歌/删除/完成/出错/释放清理等待并释放任务，`startPlayer` 在 `play()` 前确保音频长时任务有效（失败回收）；新增 `AudioInterruptRules.test.ets` 7 条并注册 `List.test.ets`。验证：`devecocli check arkts` 4 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 466 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 578 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 613/613（Failure 0 / Error 0，新增 `audio_interrupt_rules` 7 条 Success）。未做真机/模拟器后台验收（需人工验证：关闭同时播放→后台播放→其他应用播放使 NightSea 暂停→停止该应用→NightSea 自动续播；快速打断；后台手动暂停不自动续播；清理路径；同时播放开启/来电等回归；日志 tag Audio 查 `interrupt hint=...` 序列，若系统给 STOP 而非 PAUSE 需另案评估 `PAUSE_WHEN_INTERRUPTED`）；尚未 git commit。
- 2026-12-18 歌曲信息页复制按钮：取消 `SongInfoSheet` 歌名长按复制（删除 `LongPressGesture`、`accessibilityCustomActions` 与 `copyTitle()`）；标题区保留「歌名 / 歌手 · 专辑」两行并在右侧加入 36vp 圆形复制按钮（44vp `responseRegion` 热区），双层 `SymbolGlyph`（`sys.symbol.text_clipboard` / `sys.symbol.checkmark_clipboard`）经显式 `animateTo`（180ms，`Theme.EASE`）做 opacity + 0.72↔1 scale 切换；`@Local copied` 仅复制成功置 true，保持到 `songId`/`title`/`artist` 变化或关闭重开，`copyRequestToken` 作废旧异步回调；新增 `common/SongInfoCopy.ets`（`songInfoCopyText`：`歌名 - 歌手名`，歌手空/`UNKNOWN_ARTIST`/空白时仅歌名，歌名为空时保留歌手），`Clipboard.copyPlainText` 增加可选 `onResult` 回调（`SongActionSheet` 未传不受影响）；base/en_US 新增 `song_info_copied`/`song_info_copy_failed`/`copy_song_info_a11y`，更新 `Toast提示文案清单.md` 第 8 节（6 条，总数 114）；新增 `SongInfoCopy.test.ets` 5 条并注册 `List.test.ets`。验证：`devecocli check arkts` 5 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；ResourceTable 含 3 个新 key；encoding 580 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 618/618（Failure 0 / Error 0，新增 `song_info_copy` 5 条 Success）。未做 UI/真机验收（需人工验证：长按歌名不再复制、按钮位置/热区、点击后图标切换动画与粘贴内容、保持到关闭/切歌、未知歌手只复制歌名、英文界面、紧凑屏与 `SongActionSheet` 回归）；尚未 git commit。
- 2026-12-18 英文模式设置页过长文本显示不全修复：`SettingsRow` 固定高度改为 `constraintSize({ minHeight })` + 上下 8vp padding + 垂直居中，标题最多 3 行、副标题最多 2 行（保留 Ellipsis 兜底），中文单行行高仍为 56/72vp；`TEXT_CHEVRON` 摘要文本改为单行右对齐、最大宽 132vp 省略并加左侧 8vp 间距；`SettingsSections` 音量平衡/握姿两个自定义固定高度标题行改为复用 `SettingsRow`（移除未用 `SettingGlyph` 导入），两处 `TabSegmentButtonV2` 增加 `itemFontSize`/`itemSelectedFontSize`（英文 13fp、中文 14fp）；en_US 三条分段文案改短：`volume_balance_standard` Standard→Medium、`grip_mode_left` Left hand→Left、`grip_mode_right` Right hand→Right（中文 base 不改）；`CloudAudioSheet`、`SettingsBlockedSheet`、`SettingsNasSheet` 的 `SheetScaffold` 启用既有 `titleMarquee: true`。验证：`devecocli check arkts` 4 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 580 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过；增量 lint 仅多出 `SettingsSections.ets:399` 组件粒度 warning 与 `CloudAudioSheet.ets:512` LazyForEach cachedCount suggestion，均非本次逻辑新增）；全量单测 618/618（Failure 0 / Error 0）。未做英文真机/模拟器 UI 验收（需人工验证：英文下 Allow playback with other apps / Wi-Fi only for upload/download / Auto-upload after import / Automatic gain control (Experimental) / NAS connection management 与同步失败副标题换行完整显示、行高随内容增长；分段 Off/Weak/Medium/Strong 与 Auto/Left/Right 完整显示；Cloud management / NAS connection management / Blocked songs 面板标题跑马灯；中文布局与字号不变；Pura X 紧凑屏、平板/横屏双栏回归）；尚未 git commit。
- 2026-12-18 缩短设置页英文文案：仅改 en_US 资源值（中文与 ArkTS 代码不动，保留上一轮 `SettingsRow` 多行/自适应行高与面板标题跑马灯兜底）：`en_US/element/string.json` 中 `play_with_other_apps` Allow playback with other apps→Play with other apps、`cloud_audio_wifi_only` Wi-Fi only for upload/download→Wi-Fi transfers only、`cloud_audio_auto_upload_imported` Auto-upload after import→Auto-upload on import、`volume_balance` Automatic gain control (Experimental)→Auto gain (Experimental)、`nas_management` NAS connection management→NAS connections、`nas_no_connection` No connections→None、`cloud_sync_failed_force_hint` Sync failed; tap the button to force upload→Sync failed; tap to force upload、`cloud_audio_title` Cloud management→Cloud audio；`en_US/element/plural.json` 中 `nas_connection_count` one/other 改为 `%d`（主行显示 NAS connections … None / N）。验证：`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；CompileResource/CompileArkTS 重新编译成功；build SUCCESSFUL；encoding 580 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 618/618（Failure 0 / Error 0）。未做英文真机/模拟器 UI 验收（需人工验证：设置主页 Cloud audio / Wi-Fi transfers only / Auto-upload on import / Play with other apps / Auto gain (Experimental) / Sync failed; tap to force upload / NAS connections + None/N 均单行完整显示；Cloud audio 与 NAS connections 二级面板标题单行；读屏与中文布局回归）；尚未 git commit。
- 2026-12-18 同步精简设置中文文案：仅改 `base/element/string.json` 两处 value——`cloud_audio_title`「云端管理」→「云端音频」（对齐英文 Cloud audio 与既有中文术语 `cloud_sync_table_songfiles`）、`volume_balance`「音量自动增益控制（实验功能）」→「音量自动增益（实验功能）」（对齐 Auto gain (Experimental)）；英文资源、其他中文与代码均未改（行标题/面板标题/无障碍共用同一资源自动生效）。验证：`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；CompileResource/CompileArkTS 重新编译成功；build SUCCESSFUL；encoding 580 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 618/618（Failure 0 / Error 0）。未做中文真机/模拟器 UI 验收（需人工验证：设置→播放标题「音量自动增益（实验功能）」单行显示与读屏；设置→同步行与面板标题「云端音频」及副标题/无障碍；英文界面保持缩短后文案）；尚未 git commit。
- 2026-12-18 设置页页头模糊渐变：仅改 `entry/src/main/ets/pages/SettingsPage.ets`（+81/-5）。`SettingsMainPage` 由 `Column` 改为三层 `Stack`（页头 zIndex 2 / 渐变遮罩 zIndex 1 且 `HitTestMode.None` / 列表层 zIndex 0）；`SettingsListLayer` 包裹 `Scroll` 并应用 `linearGradientBlur(VisualLevel.glassBlur(), headerBlurOptions())`；`SettingsHeader` 顶部 padding 下沉到自身（`SHEET_TOP_PADDING`）并用 `onAreaChange` 实测 `headerHeightVp`；列表层 `onAreaChange` 实测 `listViewportHeight`；`headerOverlayHeight()` 兜底 `SHEET_TOP_PADDING + Theme.HIT_SIZE`，`headerBlurFraction()` clamp `[0.02, 0.9]`（首帧 0.12 兜底），`headerBlurOptions()` 生成严格递增 `FractionStop`：`[1,0]→[0.55,0.55*end]→[0,end]→[0,1]`，`GradientDirection.Bottom`；遮罩复用 `Theme.BG_TOP_STRONG(0)→BG_TOP_SOFT(0.55)→TRANSPARENT(1)`；`SettingsSingleColumn`/`SettingsTwoColumn` 顶部 padding 改为 `headerOverlayHeight()` 保持静止时内容起点不变。复用了 `SettingsPage` 的 import `VisualLevel`，未改资源/文案/主题令牌/二级面板。验证：`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；CompileResource/CompileArkTS 产物更新并 build SUCCESSFUL；encoding 580 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 618/618（Failure 0 / Error 0）。未做 UI 自动化验收（按 AI守则由用户人工验收：设置主页滚动时内容进入页头逐渐模糊淡出且静止时首组内容清晰；浅色/深色/沉浸材质页头渐变自然无硬边色带；页头区域点击不穿透到下方行且关闭按钮/各行/开关/分段可用；横屏双栏、大字体、英文界面、进出二级面板正常无闪白或列表空白；若 linearGradientBlur 引起空白/卡顿按 docs/system-picker-list-blank-case.md §5.2 方案 A 回退）；尚未 git commit。
- 2026-12-18 曲库去模糊后残留精简（保留 fadingEdge，用户确认）：① 删除恒为 0 的"列表穿过页头"死链路——`GridSurface.ets` 去 `contentStartOffset` @Param、`initialStartApplied`、`applyInitialContentStart()`（含 `scrollEdge(Edge.Top)` 首帧兜底）、`.contentStartOffset(...)` 及 `onScrollIndex` 内调用；`LibraryRootGrid.ets` 去 `topInset` 及向 GridSurface/AlphabetIndexHost 的透传；`SongListView.ets`/`PlaylistsView.ets` 去 `topInset` 参数与透传；`AlphabetIndexHost.ets`/`AlphabetIndexBar.ets` 去 `topOffset` 参数与透传（margin top 直接用 `ALPHABET_BAR_TOP`）。② 页头不再悬浮叠层：`LibraryHeaderView.ets` 迁入 `LibraryHeaderHost`（旧 `LibraryFloatingHeaderHost` 去掉 `headerHeight`）；`LibraryPageView.ets` 新增 `TopHeader()`（`Stack.linearGradient` 保留原 `BG_TOP_STRONG→BG_TOP_SOFT(0.55)→TRANSPARENT` 渐变，内部 `LibraryHeaderView` 保留 `padding top safeTop`），删除占位 Column 与 `LibraryFloatingHeaderView` 子节点；删除 `entry/src/main/ets/pages/index/components/LibraryFloatingHeaderView.ets`（-133 行）；`IndexAssembly.ets` 改用 `LibraryHeaderHost`，删除 `headerHeight` 字段、`floatingHeaderHeight()` 与不再使用的 `HEADER_CONTROL_SIZE`/`TAB_BAR_TOP_MARGIN` import。保留：`GridSurface`/`ListSurface` 的 `.fadingEdge`（及 `SURFACE_FADE_LENGTH`/`LengthMetrics`）、`LyricsPage`/`CloudAudioSheet`/`QueueSheet` 的 `fadingEdge` 与 `LyricsPage` 自己的 `contentStartOffset`、`docs/system-picker-list-blank-case.md`；上一轮 `SettingsPage.ets` 改动未动。共 10 个文件（+110/-197，净 -87 行）。验证：`devecocli check arkts` 0 errors（9 文件，全量 466 files 0 errors）；`scripts/gate.ps1` exit 0（lint Errors 0，新出现 PlaylistsView.ets:77 既有 reusable-component Warning；CompileArkTS 重新编译完成、build SUCCESSFUL；encoding 579 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 618/618（Failure 0 / Error 0）。未做 UI 自动化验收（按 AI守则由用户人工验收：曲库主页页头标题/Tabs/渐变高度与操作行位置、滚动/切 Tab/管理态/搜索/详情进出正常；紧凑折叠屏收起标题时 Tabs 与列表起点正确；歌曲/歌单根页、二级详情、歌单歌曲编辑面板的字母索引条位置与拖动定位正常；冷启动首屏在顶部、网格/行布局切换恢复位置正常；系统选择器四入口回归与当前一致无列表空白）；尚未 git commit。
- 2026-12-18 全仓 A+B 类死代码清理（用户确认清理 A 高置信死代码 + B 恒默认参数/接口收紧；保留 C 类疑似行为缺口，未改 `pushSongMetaAsync/queueSongMetaUpload` 的 `fullUpload`、`SongRemovalOptions.deleteSongMetaRows`、`scheduleSync(table?)`、`uploadSongFilesNow(force)`、`setCloudSyncEnabled`、`CAST_FEATURE_ENABLED`/`DIRECT_SOURCE_IMPORT_ENABLED` 与 `fadingEdge`）：① UI：删 `LibraryHeader.onToggleSelectAll` 整链、`WebDavDiscoveryMenu.unavailable/dlnaUnavailable` 及 `NasProtocolChooserView` 只写字段、`PlayAllHeader` 的 `title/textShadow/showPlayAll/showSort` 与 `showRowActions/detailRowActions` 恒真链、`MediaRow.titleLeading/subtitleLeading`、`CollectionRow.expanded`、`PlayerDock.wide`（及 `PLAYER_DOCK_LIFT`）、`SheetScaffold.titleLongPressA11y/onTitleLongPress/surfaceColor`、`GridSurface.cachedCount/edgeEffectMode/paddingTop`、`ListSurface.space/contentEndOffset`、`PageEdgeFade.color`、`GlassCard.radius`、`SettingsRow.trailingTextColor`、`TapButton.keepBg`、`CoverDownloadRing.loadingColor`/`DownloadingOverlay.spinnerColor`/`RingProgress.color`/`EmptyStateView.iconColor`/`SongActionRow.actionIcon+showAction`；删 `nasTabVisibilityChanged`、`EMPTY_PLAYLIST_SUMMARY`、3 处未用 import 与多处过时注释。② Host/ViewModel：`CloudLibraryHost` 删 16 成员并清理 `CloudHostContext` 14 字段 + PV 回调；`CloudAudioHost`/`FolderSyncHost`/`PlaylistPickerHost`/`LibraryHostContext.getLibraryVersion`/`IndexSheetPresenter` 3 getter/`IndexWindowController.getSafeTop` 死链清理；删 `PlaylistPickerController.pickerIndexTouching`、`CloudAudioController.settings/transferCompleted/getCloudAudioUsage`（及 `CloudAudioUsage` 模型）、`CloudLibraryController.playlistStore/libraryOps`、`PlaylistController.setPlaylistMembership`、`PlayerViewModel.requestLyricsRebuild`、`LyricsController.readLyricsOffset/isLyricsOffsetAvailable/bumpSourceVersion` + `LyricsLocalFiles` 对应方法、`AccountService.applyCredential`、`AudioLoudnessController.getMeasuredSongId`、`AudioMetadataWriter.getCurrentArtwork`、`PlaybackSessionBinder.getFavorite`、`LyricsCacheStore.markUserCleared`。③ Service/Model/Common + B：删 9 个服务零引用导出、6 个 common 零引用函数（`collect*` 与私有 `collectDistinctSorted` 等）、`CoverAccess/CoverCacheAccessImpl/CoverCacheStore.getCachedCover` 死链、`CloudTableApi/CloudSongMetaStore.uploadSongMetaNow` 死链、`LyricsCacheStore.readIndex`、`WebDavClient.password`、`CloudSyncService` 3 个未用 import；`CloudTableSetup` 6 个 ensure 方法及 `CloudTableApiHost`/`CloudMemberCoverStore`/`CloudLyricStore`/`CloudSyncService` 去 `context` 透传；`CastSessionController.endCast` 去恒真 `restoreLocal`；`CloudSyncService.recoverIfStalled/waitForIdleForMutation/syncSongFilesNow` 去恒默认参数（`CloudLibraryController` 调用同步）；`PlaybackSessionBinder.setLyrics/updateLyricLine` 去默认值；`ConfirmDialogOptions` 收紧（`cancelLabel/confirmLabel` 必填，删 `danger/autoCancel`）；`ImportSource` 删恒真 `copyToSandbox`（同步 `WebDavImportRules`/`ImportController`/`WebDavImportRules.test`）；更新 `SchemaSql`/`CloudSyncState`/`CloudSyncService` 等过时注释。**偏差说明**：`contentRevision/nasMetadataRevision` 未删除——`.ai/lessons.md:191` 与 state L16/L527-530 证明它是 NAS 元数据原地更新行的 @Param 重渲染契约，不是死代码；`IndexSheetPresenter.test.ets` mock 同步移除 3 个已删 getter（共改 2 个测试文件）。验证：`devecocli check arkts` 466 files 0 errors（build 一次全量重编译 SUCCESSFUL，后续门禁复用缓存）；`scripts/gate.ps1` exit 0（lint 0 errors，新增的 GlassCard/PlaylistsView/QueueSheet reusable-component Warning 为既有模式；encoding 579 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 618/618（Failure 0 / Error 0）。未做 UI 自动化验收（人工回归：曲库主页页头/操作行/管理态/搜索/详情/字母索引、播放队列与屏蔽名单关闭按钮行、设置各面板与确认弹窗、歌单选择面板、云同步与 WebDAV 导入/上传/下载）；尚未 git commit。
- 2026-12-18 C 类疑点清理（用户批准；C6 恒真开关与 `fadingEdge`、`contentRevision/nasMetadataRevision` 按既定决策保留；行为不变）：① C1 清 `fullUpload` 死参/不可达删除分支——`CloudLibraryController` `pushSongMeta(immediate=false)` 改名、`pushSongMetaAsync(context, token)` 去 `fullUpload`、两处 `queueSongMetaUpload(context, rows, false/true)`；`CloudSyncService` uploadQueue 回调去 `fullUpload`、`queueSongMetaUpload(context, rows, partial=false)`；`CloudUploadQueue` 删 `pendingSongMetaFull` 并改为 `partial=false` 整体替换 / `partial=true` 合并 pending；`CloudTableApi.applySongMeta(context, rows, partial=false)` 透传；`CloudSongMetaStore.SongMetaDiffResult` 删 `deleted`，`applySongMeta(context, rows, partial=false)` 删除 `toDelete`/owned-key 删除/事务 deleteSync 分支仅保留插入与更新（`fullUpload=true` 路径本就不可达）；② C2 删恒假 `SongRemovalOptions.deleteSongMetaRows`（含构造赋值）及 `SongCleanupService.deleteCloudRows` 的 `else if (options.deleteSongMetaRows)` 分支，仅 `tombstoneSongMetaRows` 推 `TABLE_SONG_META`；`SongRemovalOptions.test.ets` 删 7 条对应断言；`CloudTableApi/CloudDeleteStore/CloudUploadJournalCloudService.deleteSongMetaRows` 保留（`CloudUploadJournal` 与 `CloudAudioController` 仍需清理孤儿行）；③ C3 `CloudSyncService.scheduleSync(context, table: string)` 表名必填，删 `scheduledFullSync` 字段/清理/定时器全量分支，空表名直接 return；④ C4 `CloudSongFileStore.uploadSongFilesNow(context, rows)` 与 `CloudTableApi.uploadSongFilesNow(context, rows)` 删 `force` 参数与强写分支（唯一调用点不传）；⑤ C5 删 `CloudSyncService.setCloudSyncEnabled`，`markCloudSyncEnabled(context, enabled, source)` 去默认 `'unknown'`，`pauseForLogout`、`bindSyncAccount` 改为 `markCloudSyncEnabled` + `await applyCloudSyncEnabled(context, false)`；`SettingsCloudController` 关闭云同步同改；保留 `applyCloudSyncEnabled(true)`（设置页开启使用）。C6 `CAST_FEATURE_ENABLED`（`AudioCastController.ets:16`）与 `DIRECT_SOURCE_IMPORT_ENABLED`（`ImportConstants.ets:14`）作为编译期应急开关保留并标注。验证：`scripts/gate.ps1` exit 0（check arkts 466 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 579 files 0 U+FFFD；invalidation 466 files 0 violation；schema sync 8 tables；silent catch 86/86；V1/V2 0 violation）；全量单测 618/618（Failure 0 / Error 0）。未做真机/模拟器验收（人工回归：云同步开关/失败回退/退出登录/账号切换、云音频上传与云端管理、历史孤儿行清理未回归、USER/FOLDER_SYNC/REMOTE_DELETE 删除表现不变、播放统计同步）；尚未 git commit。
- 2026-12-18 关闭“同时播放”时后台被打断不再自动续播（用户确认，行为变更）：`AudioInterruptRules.decideOnInterruptHint` 增加必填 `allowAutoResume` 参数；false 时 PAUSE/STOP 仅在 playing 时返回 PAUSE 动作，phase 直接 NONE、keepBackgroundTask=false，RESUME/OTHER 全部 NONE 并清除等待，不再进入 `AWAIT_RESUME`/`RESUME_PENDING`；`AudioService` 新增 `appForeground=true` 字段与 `cancelInterruptWaitForBackground()`，`setAppForeground`/`setPlayWithOtherApps` 更新后调用以在后台关闭“同时播放”时清除等待并释放 `AUDIO_PLAYBACK` 长时任务；`handleAudioInterrupt` 以 `allowAutoResume = appForeground || playWithOtherApps` 决策并在日志补充 `fg=`/`mix=`；前台或开启“同时播放”时的自动续播与混音会话逻辑不变；`AudioInterruptRules.test.ets` 现有 7 条补参数 `true`，新增 `background_without_mix_pauses_without_auto_resume`、`disallowed_auto_resume_clears_pending_wait` 2 条。验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 466 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 579 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 620/620（Failure 0 / Error 0）。未做真机验收（人工验证：关闭“同时播放”→播放→后台→其他应用播放→停止，NightSea 保持暂停不自动续播且播控中心为暂停态；回到前台可手动继续播放并恢复后台播放；前台打断仍自动续播；开启“同时播放”时混音/系统打断后仍续播；来电等后台打断不再自动续播属预期）；尚未 git commit。
- 2026-12-18 歌词来源“云同步”选项标注云端记录来源：新增纯规则 `common/CloudLyricsSourceRules.ets`（`CloudLyricsRecordSource` 枚举：NONE/NETEASE/QQ/LRCLIB/IMPORTED/UNKNOWN；`cloudLyricsRecordSource(row)` 将 `SongLyricRow` 映射为来源，缺失或 `cleared` 墓碑→NONE，`api`+netease/qq/lrclib→对应枚举、其他 api detail→UNKNOWN，`local`→IMPORTED，其余→UNKNOWN；`cloudLyricsSourceAnnotationKey` 返回资源 key）。`LyricsCloudSyncService.queryRecordSource(context, song)` 按 `pull` 前置条件只读查询（未登录/云同步关闭/未初始化/无行→NONE），`LyricsController.queryCloudLyricsRecordSource(song)` 与 `PlayerViewModel.queryCloudLyricsRecordSource(songId)` 逐层透传。`SongActionSheet` 新增 `@Local cloudLyricsRecordSource/cloudLyricsRecordLoaded` 与请求 token，在 `aboutToAppear`、`songId`、`lyricsSourceSignature`、`vm.cloudSourceFilterAvailable`、进入 `LyricsSubmenu.SOURCES` 时异步刷新，disappear 作废在途结果；`sourceLabel` 在 `source === 'cloud'` 且查询完成时追加 `I18n.t(cloudLyricsSourceAnnotationKey(...))`，加载期间不显示后缀。base/en_US 各新增 6 条资源：`lyrics_cloud_source_none`（无记录）、`netease`（网易云）、`qq`（QQ音乐）、`lrclib`（LRCLIB）、`imported`（用户导入）、`unknown`（未知），英文对应 ` (No record)/(NetEase)/(QQ Music)/(LRCLIB)/(User import)/(Unknown)`。新增 `CloudLyricsSourceRules.test.ets` 4 条并注册 `List.test.ets`。验证：`devecocli check arkts` 7 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 581 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；再次 `devecocli build` exit 0（CompileResource/CompileArkTS 重新编译完成，HAP 打包成功）；全量单测 624/624（Failure 0 / Error 0，新增 `cloud_lyrics_source_rules` 4 条 Success）。未做真机/模拟器 UI 验收（人工验证：已登录开启云同步，分别准备网易云/QQ/LRCLIB/用户导入/无记录/清除墓碑/未知来源歌曲，歌词来源子菜单显示对应 `云同步（...）` 标注；切歌与重新进入子菜单刷新不串台；英文界面显示对应英文标注；手动云同步/导入后标注更新；在线歌曲不显示云同步项）；尚未 git commit。
- 2026-12-18 修复放大字号后曲库 NAS 标签文字截断（含标签单行约束）：根因为 `LibraryTabs` 的 NAS 外层 `Row` 使用首次测量的固定 `nasTabWidth` 并 `clip(true)`，`TabLabel` 两层 `Text` 未限制行数，系统字号放大后 `NAS` 换行且被裁剪。改动：`LibraryTabs.TabLabel` 两层 `Text` 均加 `.maxLines(1)`；`AppUiState` 新增 `@Trace fontScaleVersion` 与 `bumpFontScale()`；`EntryAbility` 新增 `lastFontScale`（`onCreate` 用 `this.context.config.fontSizeScale ?? 1` 初始化，`onConfigurationUpdate` 检测 `config.fontSizeScale` 变化时调用 `appUiState.bumpFontScale()`）；`Index` → `LibraryPageView` → `LibraryHeaderView` → `LibraryTabs` 逐层透传 `fontScaleVersion`；`LibraryTabs` 新增 `refreshNasTabWidth()`（仅当 NAS 可见且未收起时重新 `measureNasTabWidth()` 并同步 `nasTabFullWidth/nasTabWidth/nasItemMargin`）以及 `@Monitor('languageVersion','fontScaleVersion') onTabMetricsChanged`，顺带覆盖语言切换后的 NAS 宽度重算；未改 `HEADER_CONTROL_SIZE`、拖拽排序与展开/收起动画。验证：`devecocli check arkts` 6 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 581 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 624/624（Failure 0 / Error 0）。未做真机验收（人工验证：系统字号调大/最大档后返回 App 与冷启动 App，NAS 与其它标签均单行完整显示不换行不截断；恢复默认字号、英文界面、NAS 标签展开/收起动画、长按拖拽排序、管理态禁用回归）；尚未 git commit。
- 2026-12-18 修复最大字号下曲库标签文字垂直不居中：`LibraryTabs` 新增 `@Local tabBarHeight`（默认 `HEADER_CONTROL_SIZE`）与 `updateTabBarHeight()`，通过 `getMeasureUtils().measureTextSize` 测量当前字号下 NAS 文案行高（仅 `height` 为 number 时经 `px2vp` 转 vp），按 `Math.max(HEADER_CONTROL_SIZE, Math.ceil(textHeightVp) + TAB_ITEM_VERTICAL_PADDING * 2)` 计算标签栏高度；在 `aboutToAppear` 与 `@Monitor('languageVersion','fontScaleVersion') onTabMetricsChanged` 中调用；根 `Stack` 高度由固定 `HEADER_CONTROL_SIZE` 改为 `this.tabBarHeight`（`List` 与渐隐遮罩 100% 跟随）；`TabLabel` 改为 `Stack({ alignContent: Alignment.Center })`，NAS 外层 `Row` 增加 `.alignItems(VerticalAlign.Center)`，保证文本与胶囊高度一致并上下居中。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 581 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 624/624（Failure 0 / Error 0）。未做真机验收（人工验证：系统字号最大档下运行中切换与冷启动，标签胶囊随行高增高、文字在胶囊内上下留白对称垂直居中；恢复默认字号、英文、NAS 展开/收起、拖拽排序、管理态、页头/操作行/列表无重叠回归）；尚未 git commit。
- 2026-12-18 修复大字体模式下设置页项目图标大小不一致：根因为 `SettingGlyph` 的 `glyphSymbol` 分支直接 `SymbolGlyph(...).fontSize(24)`（number 单位 fp，随系统字号放大），而 `glyphName` 分支走 `Icon`（fontSize `${iconSize}vp` + 固定 width/height），导致同时播放/通知管理/智感握姿三个系统 Symbol 图标在大字体下明显大于其它图标。改为 `.fontSize(`${Theme.ICON_SIZE_DEFAULT}vp`)` 并补充 `.width(Theme.ICON_SIZE_DEFAULT).height(Theme.ICON_SIZE_DEFAULT)`，与 Icon 固定 24vp 盒模型一致；颜色/字重/间距/行高不变。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 581 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；再次 `devecocli build` exit 0（CompileArkTS 重新编译成功、HAP 打包成功）；全量单测 624/624（Failure 0 / Error 0）。未做真机验收（人工验证：大字体/最大字号下设置页所有行左侧图标视觉尺寸一致、垂直居中；默认字号、深色、英文、滚动设置页回归）；尚未 git commit。
- 2026-12-18 云端音频菜单“全选”按钮改为图标：`CloudAudioSheet.HeaderTrailing` 删除文本胶囊 Button，改用 `TapButton`（`iconName: 'select-all'`、`hitSize: Theme.HIT_SIZE`、`bg: Theme.WHITE_08`、`iconSize: Theme.ICON_SIZE_SMALL`、`color: Theme.TEXT_2`、`disabled: this.busy`、`accessibilityLabel` 按 `allSelected()` 在 `cloud_audio_unselect_all`/`cloud_audio_select_all` 间切换、`onTap` 仍调用 `toggleSelectAll()`）；保留 `entries.length > 0` 显示条件，保留两条文案资源供无障碍朗读使用；新增 `TapButton` import；未改 ActionBar 下载/删除图标按钮与选择逻辑。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 581 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 624/624（Failure 0 / Error 0）。未做真机验收（人工验证：云端音频菜单有条目时标题栏右侧显示圆形 select-all 图标按钮且无文本，与关闭/返回按钮风格一致；点击可全选/取消全选；busy 禁用淡出；无条目隐藏；英文、长标题与返回模式回归）；尚未 git commit。
- 2026-12-18 加宽迷你播放器封面进度环：`MiniPlayer.ets` 用 `MINI_RING_STROKE = 3` 替换 `MINI_RING_OUTSET`，`ringSize()` 改为 `Theme.MINI_COVER + MINI_RING_STROKE * 2`（44→50vp），并向 `MiniProgressRing` 传 `strokeWidth: MINI_RING_STROKE`；`MiniProgressRing.ets` 新增 `@Param strokeWidth: number = 2` 并透传给 `RingProgress`。环带由 2vp 加宽到 3vp，内径仍为封面 44vp（内缘贴合封面外缘，不入侵封面），外扩 3vp 位于迷你播放器 64vp 高、上下 padding 10vp、左 padding 12vp 与封面右侧 12vp 间距内，不裁切、不挤压文字/按钮；共享封面转场坐标尺寸、点击热区与 `RingProgress` 默认参数不变。验证：`devecocli check arkts` 2 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 581 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；再次 `devecocli build` exit 0（CompileArkTS 重新编译成功、HAP 打包成功）；全量单测 624/624（Failure 0 / Error 0）。未做真机验收（人工验证：播放歌曲观察迷你播放器封面进度环明显加宽且内缘不压封面、无裁切/遮挡；深色/浅色、点击封面展开播放页再返回转场、播放/切歌进度更新正常；其它位置进度环不变）；尚未 git commit。
- 2026-12-18 列表行 NAS 上传封面进度环改为外圈 3vp（用户确认仅列表行圆形封面）：`LibraryConstants` 新增 `COVER_PROGRESS_RING_STROKE = 3`，`MiniPlayer` 移除本地 `MINI_RING_STROKE` 改为复用该常量；`SongRow` 新增 `isUploadRing()`/`coverRingSize()`/`coverRingStrokeWidth()`，NAS 上传态（下载覆盖优先）传 `ringSize = Theme.ROW_COVER + COVER_PROGRESS_RING_STROKE * 2`（48→54vp）、`ringStrokeWidth = 3`，NAS 下载/导入态保持 `ringSize = ROW_COVER` 与默认 2vp；`CoverDownloadRing.ringDiameter()` 去掉 `Math.min(coverDimension)` 封顶以支持大于封面的外圈环并更新注释（根 Stack 仍固定封面尺寸居中溢出，不移动遮罩/图标）。网格卡片 `SongCard` 及其它进度环调用不变。验证：`devecocli check arkts` 4 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 581 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 624/624（Failure 0 / Error 0）。未做真机验收（人工验证：列表布局上传歌曲到 NAS，排队/上传中/完成三态进度环 3vp、位于 48vp 圆形封面外圈、内缘贴合封面不压封面且无裁切，遮罩/loading/上传图标/完成 check 居中；列表行 NAS 下载/导入环与网格卡片保持原样回归）；尚未 git commit。
- 2026-12-18 修复 NAS 在线切歌时迷你播放器进度环先闪到 100%：根因为 `OnlinePlaybackController.playNasOnline/playOnlineIndex/nextOnline/previousOnline` 先同步 reset `positionMs=0/durationMs=0`，而 `startOnlineTarget` 需先 `await resolveNasStreamSource`（WebDAV 读 keystore 密码 / DLNA 请求元数据），解析完成才调用 `audio.loadOnline` 递增 `AudioService.token`；解析窗口内旧 AVPlayer 的 100ms `timeUpdate` 仍被转发给 `PlayerViewModel.handleTime` 把 `positionMs` 写回旧进度，`MiniProgressRing` 在 `durationMs=0` 时传 `total: 1` 导致环显示 100%。修复：`AudioService` 新增 `invalidatePlayerCallbacks()` 同步 `token++` 立即作废旧播放器进度/状态/完成/错误回调；`OnlinePlaybackAudio` 接口及 `PlayerViewModel.buildOnlinePlaybackAudio()` 接线；`startOnlineTarget` 在 `await resolveNasStreamSource` 前同步调用；`MiniProgressRing` 新增 `ringValue()`，时长 `<=0` 显示 0、否则裁剪到 `[0, duration]` 兜底；`OnlinePlaybackController.test.ets` fake 补 `invalidatePlayerCallbacks` 并新增 `invalidates_old_player_callbacks_before_source_resolution` 用例。验证：`devecocli check arkts` 5 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 581 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 625/625（Failure 0 / Error 0，新增 1 条 Success）。未做真机验收（人工验证：NAS 在线播放 WebDAV/DLNA 歌曲，通过迷你播放器下一首/左右滑切歌/队列选曲/自然播完切歌，进度环不再闪现 100%，直接归零并随新曲推进；本地切歌、暂停/继续、拖动进度、全屏进度条与播到末尾满环回归）；尚未 git commit。
- 2026-12-18 替换歌词菜单两个图标：`Icons.iconSymbol` 新增 `character-square → $r('sys.symbol.character_square')`、`word-viewfinder → $r('sys.symbol.word_viewfinder')`；`SongActionSheet` 中「歌词来源」入口行改用 `word-viewfinder`，「显示罗马音」开关行改用 `character-square`（「显示翻译」、桌面歌词与来源子菜单图标不变）。验证：`devecocli check arkts` 2 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）。未做真机验收（人工验证歌词菜单两个图标替换、可用/不可用置灰颜色及其他图标无回归）；尚未 git commit。
- 2026-12-18 上传到 NAS 面板改自适应高度半模态：`IndexSheetPresenter` 将 `SheetKind.NAS_UPLOAD` 从 `SheetSize.LARGE` 改为 `SheetSize.FIT_CONTENT`（对所有屏型生效），`sheetKeyboardAvoidMode()` 对 `NAS_UPLOAD` 与 `WEBDAV_IMPORT` 一样返回 `NONE`（沿用面板 `bottomInset` 手动键盘避让，避免双重避让）；`NasUploadSheet` 新增 `windowHeightVp` 参数与 `listHeight(rowCount)`（内容高度按 `SHEET_ROW_HEIGHT` + `LIST_ROW_GAP=4` 计算，封顶 `LIST_MAX_HEIGHT=420` 并按 `窗口高度 - SHEET_CHROME_RESERVE(320) - 键盘高度` 收缩，超出后列表内滚动），去掉 `fillHeight: true` 与所有 `layoutWeight(1)`，连接/目录空态与加载态改用固定 `BODY_PLACEHOLDER_HEIGHT=160` 居中占位，移除上传中空白内容分支避免关闭动画高度跳变；`SheetHostView` 向 `NasUploadSheet` 透传 `windowHeightVp`；`IndexSheetPresenter.test.ets` 补充 `NAS_UPLOAD` 高度 `FIT_CONTENT` 与键盘避让 `NONE` 断言。验证：`devecocli check arkts` 4 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 581 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 625/625（Failure 0 / Error 0）。未做真机验收（人工验证：上传到 NAS 面板不再全屏，随连接数/目录数/空态/新建文件夹表单自适应高度且多行时列表封顶可滚动；新建文件夹键盘弹出时输入框/按钮可见且无双重顶飞；切换连接/目录/返回/开始上传关闭正常；其他半模态高度与键盘行为回归）；尚未 git commit。
- 2026-12-18 歌曲更多菜单「上传到NAS」改为原地切换半模态：根因为 `UploadActionController.uploadNas` 先 `finishSource(SONG)` 调 `host.closeActionSheet()` 让 `SONG_ACTIONS` 进入关闭动画并把 active 置 NONE，随后 `openNasUpload` 的 `requestShowSheet(NAS_UPLOAD)` 只能排队到 `onDisappear` 后重开；而「上传」目标菜单路径直接 `session.show(UPLOAD_OPTIONS, NONE)` 原地替换。修复：`UploadActionController.uploadNas` 的 SONG 分支在有效歌曲时不再预关闭更多菜单（无有效歌曲仍先 `closeActionSheet()` 再 toast `nas_upload_no_local`），SELECTION 分支与 cloud 上传的 `finishSource` 不变；`IndexAssembly` 新增 `closeUploadActionSheetIfActive()`，在 `openNasUpload` 的忙碌/无有效歌曲/无歌曲返回分支及 `showNasUploadSheet` 忙碌分支先关闭当前 `SONG_ACTIONS` 再 toast；有效路径 `showNasUploadSheet` 的 parent 为 NONE，`router.requestShowSheet` 在 OPEN 阶段直接 `sheet.show(NAS_UPLOAD, NONE)` 原地替换 `SONG_ACTIONS`，无关闭动画与重开空档；`UploadActionController.test.ets` 更新单曲 NAS 上传不再预关闭断言（`uploads_single_song_to_nas_without_closing_action_sheet_first`、`routes_target_menu_actions_by_song_id_source` 的 close 计数 1）并新增无本地歌曲仍关闭用例；`SheetSession.test.ets` 新增 `replaces_song_actions_with_nas_upload_in_place`。验证：`devecocli check arkts` 4 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 467 files 0 errors；lint Errors 0；build SUCCESSFUL；encoding 581 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 627/627（Failure 0 / Error 0，新增 2 条 Success）。未做真机验收（人工验证：仅 NAS 可用时歌曲更多菜单「上传到NAS」点击后不先关闭/不闪动画，直接切换为自适应高度 NAS 面板，单连接自动进目录、多连接显示列表；「上传→上传到 NAS」、播放页/歌词页「上传到 NAS」、管理栏多选直传、上传完成关闭与返回层级回归；NAS 上传中/无可上传歌曲时更多菜单关闭并提示旧文案）；尚未 git commit。
- 2026-12-18 曲库布局切换移至设置页「交互」分组（待真机验收）：移除 `LibraryHeader` 顶部 songrow/songcard 切换 `HeaderActionButton` 及整条透传链路（`LibraryHeader` 的 `listRowsLayout`/`onToggleListLayout`、`LibraryHeaderHost`/`LibraryHeaderView`/`LibraryPageView`/`IndexAssembly.buildHeaderHost` 对应成员）；`SettingsSections` 将 `GripSection` 重构为 `InteractionSection`，新增 `@Param listRowsLayout`/`@Event onSelectLayout` 与 `layoutItems`（列表 / 网格），在同一 `GlassCard` 内智感握姿块上方加入与智感握姿同结构的 `SettingsRow(glyphSymbol: sys.symbol.square_grid_2x2, title: 曲库布局)` + `TabSegmentButtonV2`（索引 0=列表↔`listRowsLayout=true`、1=网格↔false，复用 `segmentFontSize()` 与 `enableStateAnimation`）；`SettingsPage` 新增 `@Param listRowsLayout`/`@Event onSelectLayout`，单栏 `SettingsSingleColumn` 与双栏 `SettingsTwoColumn` 两处 `GripSection()` 替换为 `InteractionSection({ listRowsLayout, onSelectLayout })`；`Index.SheetContent()` 向 `SettingsPage` 传入 `this.state.listRowsLayout` 与 `onSelectLayout`，`toggleListLayout()` 改为 `setListRowsLayout(listRows)`（相等守卫，保留 `layoutSwitching` + 120ms 淡入、`LIST_ROWS_LAYOUT_KEY` 持久化、`@Monitor('state.listRowsLayout')` 重载），`buildPageOps()` 与 `IndexPageOps` 移除 `toggleListLayout`；base/en_US 新增 `library_layout_title`（曲库布局 / Library layout）、`library_layout_list`（列表 / List）、`library_layout_grid`（网格 / Grid）。验证：`devecocli check arkts` 7 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint incremental Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation 470 files 0 violation；schema sync 8 tables；silent catch 86/86；V1/V2 0 violation）；全量单测 632/632（Success 632 / Failure 0 / Error 0）。未做真机/模拟器 UI 验收（人工验证：曲库主页/歌单详情/分组详情页头不再显示列表/网格切换按钮，搜索/导入/设置/返回正常；设置页「交互」分组同一卡片内「曲库布局」位于「智感握姿」上方，样式/间距/圆角一致，竖屏单栏与横屏双栏均显示，英文列表/网格不截断；默认选中「列表」，点「网格」后关闭设置曲库歌曲/歌单/分组/二级详情切为 SongCard 网格，重开设置选中态与重启持久化正确；点回「列表」恢复 SongRow；智感握姿分段行为不变）；尚未 git commit。
- 2026-12-18 曲库布局图标跟随选项 + 分段控件图标与文字同行：根因/限制：`TabSegmentButtonV2` 的 `SegmentButtonV2Items` 同时配置 `text` 与 `symbol` 时走官方 hybrid 双行布局（系统 doubleline 高度 60/64vp，图标在文字上方），无法同行。改动（仅 `SettingsSections.ets` 的 `InteractionSection`）：移除 `layoutItems` 与原布局项 `TabSegmentButtonV2`，改为自定义内联分段控件——外层 `Row` 左右/底部沿用 `Theme.PAGE_PADDING`，内层容器 `minHeight 40vp`、`padding 2vp`、`borderRadius 20vp`、背景 `$r('sys.color.segment_button_v2_tab_button_background')`；两个等宽（`layoutWeight(1)`）分段各自 `Row{ SymbolGlyph + Text }` 水平居中同行（图标 18vp、间距 6vp、文字 14fp/英文 13fp、Medium、单行），分段 `minHeight 36vp`、`borderRadius 18vp`，选中背景 `$r('sys.color.segment_button_v2_tab_selected_item_background')`、未选中透明，图标/文字选中 `$r('sys.color.font_primary')` / 未选中 `$r('sys.color.font_secondary')`，用 `Theme.D_PRESS` + `Theme.EASE` 做背景过渡；列表项用 `sys.symbol.square_text_grid_1x2`、网格项用 `sys.symbol.square_grid_2x2`，点击分别调用 `onSelectLayout(true/false)`，每项带 `accessibilityText`/`BUTTON` 角色；行首 `SettingsRow.glyphSymbol` 已随 `listRowsLayout` 在同样两个符号间切换；新增文件内常量 `LAYOUT_SEGMENT_*` 与 `layoutSegmentFontSize()`；未改智感握姿 `TabSegmentButtonV2` 与状态/持久化逻辑。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint incremental Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL 且 CompileArkTS 重新编译；encoding 586 files 0 U+FFFD；invalidation 470 files 0 violation；schema sync 8 tables；silent catch 86/86；V1/V2 0 violation）；全量单测 632/632（Success 632 / Failure 0 / Error 0）。未做真机/模拟器 UI 验收（人工验证：设置→交互「曲库布局」两个分段各自图标与「列表/网格」文字在同一行水平居中、不换行不截断，选中胶囊高亮与未选中弱化、切换平滑，整体高度 40vp 与下方智感握姿分段视觉一致；行首图标随选中项在列表/网格图标间切换并持久化；英文/大字体/横屏双栏、点击切换与读屏正常；智感握姿分段不受影响）；尚未 git commit。
- 2026-12-18 曲库布局图标切换过渡动画：`SettingGlyph.ets` 新增 `SYMBOL_SWAP_OUT_MS=90` / `SYMBOL_SWAP_IN_MS=150` / `SYMBOL_SWAP_OUT_SCALE=0.76`，以 `@Local shownSymbol/symbolOpacity/symbolScale` + `swapToken/swapTimer` 接管 Symbol 渲染：`aboutToAppear` 直接同步初始 symbol（不播动画），`@Monitor('symbol')` 经 `isSameSymbol`（`===` 或 `Resource.id` 相等）过滤静态重建误触发后，先 `animateTo` 淡出缩小（90ms，`Theme.EASE`），定时替换 `shownSymbol` 再 `animateTo` 淡入放大回 1（150ms）；`aboutToDisappear` 清理定时器并递增 token，快速连续切换只执行最后一次；`SymbolGlyph(this.shownSymbol)` 增加 `.opacity(this.symbolOpacity)` / `.scale({ x, y })`，`glyphName` Icon 分支不变。`SettingsSections.ets` 两个布局分段项的 `SymbolGlyph` 与 `Text` 在 `.fontColor(...)` 后追加 `.animation({ duration: Theme.D_PRESS, curve: Theme.EASE })`，使图标/文字颜色与胶囊背景动画同步。验证：`devecocli check arkts` 2 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint incremental Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL 且产物缓存含新动画代码；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 632/632（Success 632 / Failure 0 / Error 0）。未做真机/模拟器 UI 验收（人工验证：设置→交互→曲库布局点击「网格/列表」行首图标淡出缩小后切换符号并淡入放大，无闪跳；快速连续来回点击动画不叠加且最终图标与选中项一致；关闭重开设置无入场动画；分段图标/文字颜色随选中态平滑过渡与胶囊同步；智感握姿、播放、通知、存储等静态图标无多余动画；英文、大字体、横屏双栏回归）；尚未 git commit。
- 2026-12-18 智感握姿图标随档位实时刷新并过渡：`SettingGlyph.ets` 新增 `@Param symbolFlipX`（默认 false）、`SYMBOL_FLIP_MS=180`、`@Local symbolFlipScale`（1 正常 / -1 镜像）与 `targetSymbolId`/`targetFlipX`；`aboutToAppear` 同步初始 symbol 与翻转（无入场动画）；`@Monitor('symbol', 'symbolFlipX')` 用目标符号 id + 翻转值过滤重复通知后：同一符号仅翻转变化时 `animateTo` 平滑过渡 `symbolFlipScale`（并复位 opacity/scale 防中途卡住），符号变化时沿用 90ms 淡出缩小 → token 校验后替换 `shownSymbol` 并同步翻转 → 150ms 淡入放大；`SymbolGlyph` 的 `.scale` 改为 `{ x: symbolScale * symbolFlipScale, y: symbolScale }`。`SettingsRow.ets` 新增 `@Param glyphFlipX` 并透传 `symbolFlipX`。`SettingsSections.ets` 导入 `GripMode`，`InteractionSection` 新增 `gripIconMode()`（不支持自动时非左手统一按右手，与 UI 规则一致）、`gripGlyphSymbol()`（自动 `sys.symbol.character_arrow_2_circlepath`，左手/右手 `sys.symbol.phone_and_hand`）、`gripGlyphFlipX()`（右手 true），智感握姿 `SettingsRow` 改为传入动态 `glyphSymbol` / `glyphFlipX`，依赖 `gripState.mode`/`supported`（@Trace）随分段点击实时刷新。验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint incremental Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL 且 CompileArkTS 重新编译；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 632/632（Success 632 / Failure 0 / Error 0）。未做真机/模拟器 UI 验收（人工验证：设置→交互→智感握姿自动显示循环箭头图标，切左手淡出/淡入过渡为正常手形，切右手同图标平滑横向翻转镜像，切回自动恢复循环箭头且无闪跳；快速连续切换不叠加错乱、最终图标与档位一致；不支持自动设备的惯用手页面左手正常手形/右手镜像手形，遗留自动值落右手时同镜像；重开设置/重启后图标立即可见无入场动画；曲库布局行与其他设置行回归正常）；尚未 git commit。
- 2026-12-18 智感握姿分段选项加入图标（与文字同行）：`SettingsSections.ets` 的 `InteractionSection` 移除智感握姿的 `TabSegmentButtonV2` 及 `itemsWithAuto`/`itemsManual`/`currentItems()`/`selectedIndex()` 与 `gripIndexFromMode`/`gripModeFromIndex` 导入，改为与曲库布局一致的自定义内联分段控件（共用 `LAYOUT_SEGMENT_*` 尺寸/圆角/系统 `segment_button_v2_*` 背景、`layoutSegmentFontSize()`、`layoutSegmentColor()` 与 120ms 颜色过渡动画）；支持自动设备显示三项「自动（`sys.symbol.character_arrow_2_circlepath`）/ 左手（`sys.symbol.phone_and_hand`）/ 右手（`sys.symbol.phone_and_hand` + `.scale({ x: -1, y: 1 })` 镜像）」，不支持自动设备仅显示左手/右手两项；新增 `isGripAutoSelected()` / `isGripLeftSelected()` / `isGripRightSelected()`（复用 `gripIconMode()`，不支持自动时非左手按右手处理），点击分别调用 `gripState.setMode(GripMode.AUTO/LEFT/RIGHT)`；行首图标仍由 `gripGlyphSymbol()`/`gripGlyphFlipX()` 实时驱动并经 `SettingGlyph` 过渡。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint incremental Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL 且 CompileArkTS 重新编译；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 632/632（Success 632 / Failure 0 / Error 0）。未做真机/模拟器 UI 验收（人工验证：设置→交互→智感握姿三段各自「图标+文字」同一行水平居中不截断，自动项循环箭头、左手项正常手形、右手项镜像手形；选中胶囊高亮与图标/文字颜色过渡平滑；不支持自动设备「惯用手」仅两段左手/右手且等分宽度；点击切换行首图标与分段选中态实时同步，自动↔左手↔右手过渡/翻转动画与之前一致；英文、大字体、横屏双栏、读屏与曲库布局分段回归正常）；尚未 git commit。
- 2026-12-18 曲库布局网格图标替换：`SettingsSections.ets` 中曲库布局行首动态图标与分段「网格」项由 `sys.symbol.square_grid_2x2` 改为用户指定的 `sys.symbol.grid`（SDK `sysResource.js` 确认存在），列表图标仍为 `sys.symbol.square_text_grid_1x2`；动画/翻转/选中逻辑不变。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint Errors 0 既有基线；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 632/632（Success 632 / Failure 0 / Error 0）。未做真机 UI 验收（人工验证：设置→交互→曲库布局行首切网格及分段「网格」项均显示 `sys.symbol.grid` 图标，切换过渡动画正常；列表图标与智感握姿图标不受影响）；尚未 git commit。
- 2026-12-18 交互设置改回官方分段组件并修复「智感握姿↔惯用手」行首图标动画：`SettingsSections.ets` 的 `InteractionSection` 删除自定义分段控件常量/helper/内联渲染（`LAYOUT_SEGMENT_*`、`layoutSegmentFontSize/Color`、`isGrip*Selected`），恢复官方 `TabSegmentButtonV2` + `SegmentButtonV2Items`（`text + symbol` 双行竖排 hybrid，`enableStateAnimation: true`，复用 `segmentFontSize()`）：曲库布局列表 `square_text_grid_1x2` / 网格 `sys.symbol.grid`；智感握姿自动 `character_arrow_2_circlepath` / 左手 `phone_and_hand` / 右手 `phone_and_hand` + `symbolModifier`（`SymbolGlyphModifier` 构造后 `scale({ x: -1, y: 1 })` 镜像），不支持自动时切换为两项「左手/右手」；恢复 `currentItems()`/`selectedIndex()` 与 `gripIndexFromMode`/`gripModeFromIndex` 回调；新增 `@Local grip: GripState`、`gripGlyphTransitionKey` 与 `@Monitor('grip.supported')` 递增触发器，并传给智感握姿 `SettingsRow.glyphTransitionKey`。`SettingGlyph.ets` 新增 `@Param transitionKey`、`seenTransitionKey`、`pendingTransitionTimer`，`@Monitor('symbol','symbolFlipX','transitionKey')` 改为 `setTimeout(0)` 单帧合并 `applyGlyphTransition()`：符号变化走淡出缩小→淡入放大，同符号翻转走 180ms 翻转，仅 `transitionKey` 变化（图标不变）时同样重放淡出缩小→淡入放大脉冲；`aboutToDisappear` 清理两个定时器；`SettingsRow.ets` 新增 `glyphTransitionKey` 透传。验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint incremental Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL 且 CompileArkTS 重新编译；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 632/632（Success 632 / Failure 0 / Error 0）。未做真机/模拟器 UI 验收（人工验证：三处分段显示官方双行图标+文字，点击切换胶囊动画与上方音量自动增益一致；右手分段图标经 symbolModifier 横向镜像生效；页面「智感握姿→惯用手」时行首图标有淡出淡入/翻转或同图标脉冲动画；快速连续切换、英文/大字体/横屏双栏与其它设置行回归正常）；尚未 git commit。
- 2026-12-19 修复单表云同步失败阻塞、NAS 连接版本冲突与“同步失败（错误码 1）”提示：`CloudSyncProgress.ets` 新增 `CloudTableSyncOutcome`/`CloudSyncRunOutcome`/`resolveSyncRunOutcome`（逐表结果汇总：成功表与失败表独立、首失败码/空消息兜底 `failed items: N`）；`CloudSyncService.ets` 删除 `syncTableBatch`/`CloudTableSyncResult` 多表批处理，改为 `syncSingleTable` 按请求表顺序逐表 `store.cloudSync(mode,[table])`（保留进度合并、playlists 重试、取消代际、超时/看门狗与 stale delete log 修复；仅 code=3 中止后续表），`lastSucceededTables`/`lastFailedTables` 取代 `lastSyncTables`，`didLastSyncInclude` 仅认成功表，`syncSingleTable` 成功后仍汇总；`runCloudSync` 在 TIME_FIRST 且 `nasconnections` 失败时做一次 `SYNC_MODE_CLOUD_FIRST` 冲突恢复并记录 `nasconnections sync failed, trying cloud-first recovery`/`nasconnections conflict recovered via cloud-first`，失败表计入整体 FAILED 但成功表仍触发监听；`syncNow` 在非中止代际结束通知监听（`setSyncListener(succeededTables, failedTables)`）且仅整体 SUCCESS 时抑制 dataChange 回声；`syncAndQueryPlaylists` 改为等待空闲后判断 `didLastSyncInclude(playlists)`；`CloudUiBridgeController`/`CloudHosts`/`PlayerViewModel`/`CloudLibraryController` 新增 `onCloudSyncFailed` 透传，失败表含 `nasconnections` 时将 NAS 角标置 `nasConnectionStatusReady=true` 并清空 keys/pending（NOT_UPLOADED 取代永久 LOADING）；`CloudSyncPresentation.ets` 新增 `cloudSyncTableLabelKey`/`failedSyncTableKeys`/`syncFailureHasOtherTables`/`syncFailureTableMessageKey`/`syncFailureFallbackKey`，`SettingsCloudController.syncFailureMessage` 改为已知错误码映射→真实消息→失败表可读文案（“%s同步失败，请稍后重试”/“其余数据已同步，%s同步失败，请稍后重试”，表名经 `list_separator` 拼接）→`cloud_sync_failed_generic`，删除 `cloud_sync_failed_code`；base/en_US 新增 `cloud_sync_failed_tables`/`cloud_sync_partial_failed_tables`/`cloud_sync_failed_generic`，`Toast提示文案清单.md` 同步补 3 条。验证：`devecocli check arkts` 10 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint incremental Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；touch 后 `devecocli build` 重新编译 CompileResource/CompileArkTS/PackageHap 成功（exit 0）；全量单测 640/640（Success 640 / Failure 0 / Error 0，新增 4 条 `CloudSyncProgress` 逐表汇总 + 4 条 `CloudSyncPresentation` 失败表文案 key/映射用例）。真机验证（MatePad Pro `192.168.3.11:44345`，已安装新构建）：启动同步首轮 nasconnections 仍因 3 条旧墓碑报 `code=1 failed=3` 后自动进入 `nasconnections sync failed, trying cloud-first recovery`，cloud-first 成功 `nasconnections:18/18 code=0` 并打印 `nasconnections conflict recovered via cloud-first`，首轮整体 `cloud sync finished: 23/23 tables=8`；随后 TIME_FIRST 全量同步 8 表 78/78 成功，无新增 409、无 `cloud sync failed`；NAS 角标应不再长期“同步中”。未做 UI 点击验收（人工验证：设置页手动同步若失败显示“NAS 连接同步失败，请稍后重试”/“其余数据已同步，NAS 连接同步失败，请稍后重试”而非错误码 1，正常时显示同步完成；NAS 卡片角标恢复已上传/待上传而非同步中）；尚未 git commit。
- 2026-12-19 剩余自绘交互控件替换为官方组件（待人工 UI 验收）：`ProgressBar` 去掉 `Slider(opacity 0)` + 自绘轨道，改为单个官方 `Slider(SliderStyle.NONE)` 直接绘制轨道（`selectedColor/trackColor/trackThickness/trackBorderRadius/selectedBorderRadius`，保留 seek/预览/无障碍/active 状态与 160ms `.animation`，删除 `playedWidth`）；`SelectOverlay` 删除自绘圆/勾选图标改为官方 `Checkbox(name:'card-select', shape:CheckBoxShape.CIRCLE, hitTestBehavior:HitTestMode.None)` 并移除 `iconSize` 参数（`SongCard` 同步去参，`CollectionCard` 不变）；`PlayCircle` 根节点改为官方 `Button({type:ButtonType.Circle,stateEffect:true})` 透明底承载主色/置灰双层与图标，删除 `onPressDown/onPressUp/onTouch`，`PlayControls.MainButton` 与 `MiniPlayer` 删除 playScale/playDown/playUp 与额外缩放（`PlayAllHeader` 只保留整行 playAllScale 不改）；`PillActionButton` 改为官方 `Button({type:ButtonType.Capsule,stateEffect:true})` + 子 Row，删除手写 pressed/缩放/冗余 ACCENT→ACCENT 渐变；统一手写文字/图标按钮为官方 `Button`（系统 stateEffect）：`CreatePlaylistSheet`（取消/创建）、`NasUploadSheet`（新建文件夹圆形按钮/取消/确认）、`NasUploadBar`（上传按钮）、`WebDavLoginPrompt`（取消/登录）、`WebDavConnectionFormView`（测试/保存）、`WebDavConnectionListView`（新增连接）、`WebDavDiscoveryMenu.FooterButton`（停止/重扫）、`SettingsSheets.RestoreAllAction`、`PlaylistEditSheet.DoneAction`、`LibraryHeader` 搜索取消、`SongInfoSheet`（刷新封面/复制）、`SongActionRow`（移除）、`SongCard`（更多/收藏）、`SongRow`（收藏/更多，保留行内 SymbolGlyph）、`ManageBar`（下载/收藏/加入歌单/上传/屏蔽/删除操作 Button 化，保留原禁用/置灰/守卫）；保留列表选项行/卡片/可点文字/`LibraryTabs`/`TapButton`/桌面卡片与既有 `stateEffect:false` 按钮。验证：`devecocli check arkts` 21 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint incremental Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation 470 files 0 violation；schema sync 8 tables；silent catch 86/86；V1/V2 0 violation）；全量单测 640/640（Success 640 / Failure 0 / Error 0）。未做真机/模拟器 UI 验收（人工验证：播放页/迷你播放器进度条轨道全宽、颜色/圆角/无手柄正常，按住/拖动 8→12vp 加粗动画是否平滑（若 `trackThickness` 不支持动画则按方案回退 ProgressBar 为原自绘轨道）；主播放/播放全部/迷你播放器/PillActionButton 按压为系统 stateEffect 且点击只触发一次；歌曲卡片/歌单卡片多选 Checkbox 位置与样式正常；新建歌单/NAS 上传/新建文件夹/WebDAV 登录/测试/保存/新增连接/发现按钮/歌单编辑完成/库页取消搜索/恢复全部/歌曲与歌单行操作/管理栏操作按钮尺寸、圆角、描边、loading、禁用与点击守卫正常且不误触整行/整卡）；尚未 git commit。
- 2026-12-19 修复官方组件替换后的三处 UI 回归：`PlayCircle` 根按钮改为 `stateEffect:false`（透明底自定义内容下系统按压不可见）并恢复 `onPressDown/onPressUp` 事件（Button `onTouch` Down/Up/Cancel 触发）；`PlayControls.MainButton` 恢复 `playScale`/`mainDown`/`mainUp`（`animateTo` 120ms `Theme.EASE`，按下 `Theme.PRESS_CONTROL=0.96`、松开回到 1）并传给 `PlayCircle` + `.scale`；`MiniPlayer` 恢复 `playScale`/`playDown`/`playUp`（90ms/150ms，`MINI_PRESS_SCALE=0.9`）+ `.scale`；`PlayAllHeader` 整行缩放不变。`SongCard` 副标题行收藏按钮渲染条件改为 `showFavorite && (showActions || selectable)`，`FavoriteButton` 在 `selectable` 时 `Visibility.Hidden` + `enabled(false)` + `hitTestBehavior(None)` + `accessibilityLevel('no')`，保留 28vp 宽高与 4vp 左边距占位，使网格正常态与管理态歌名/歌手间距和卡片高度一致（不可选/无收藏卡片两态均不占位）。`SongRow` 更多按钮改为 Button 直接居中 `SymbolGlyph`（删除内部 Row 的 `moreAlignRight → FlexAlign.End`），并移除 `SongRow`/`SongEntryView`/`SongListView`/`CategoryDetailView` 的 `moreAlignRight` 参数与透传。验证：`devecocli check arkts` 8 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 640/640。未做真机 UI 复测（人工复测：播放页/歌词页主播放按钮与迷你播放器按压缩放恢复；网格正常/管理态卡片高度与歌名/歌手间距一致；列表更多图标居中于 40vp 点击区且点击/按压正常）；尚未 git commit。
- 2026-12-19 列表模式收藏/更多按钮按压取消背景：`SongRow.ets` 的收藏按钮与更多按钮 `Button({ type: ButtonType.Normal, stateEffect: false })`（原 `stateEffect: true` 会在按压时显示系统背景/高亮），保留透明底、尺寸/居中、`accessibilityText/Level`、收藏弹跳 `playFavoritePop()` 与 `onFavorite/onMore` 点击逻辑；网格 `SongCard` 与其他 Button 不动。验证：`devecocli check arkts` SongRow 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 640/640。未做真机 UI 复测（人工验证：列表模式按住/松开收藏与更多按钮不出现灰色/高亮/水波纹背景，点击与收藏心形弹跳、更多菜单正常；管理态勾选框与整行点击回归）；尚未 git commit。
- 2026-12-19 统一播放全部旁来源/排序/管理/全选按压反馈：`TapButton.ets` 新增 `@Param useSystemPressEffect: boolean = true` 并透传给内部 Button `.stateEffect(this.useSystemPressEffect)`（默认 true 保持其他调用方不变）；`PlayAllHeader.ets` 四个按钮均传 `useSystemPressEffect: false` 关闭系统按压背景，新增 `sourcePressScale`/`managePressScale` 与 `sourceDown/sourceUp`、`manageDown/manageUp`（90ms 按下缩到 0.9 / 150ms 松开回 1，`Theme.EASE`），来源外层缩放改为 `sourceIconScale * sourcePressScale`、管理改为 `manageButtonScale * managePressScale`，排序/全选原有缩放保留；`onSourceFilterChanged` 复位 `sourcePressScale = 1`，`onManageModeChanged` 复位 `managePressScale = 1`、`selectAllPressScale = 1` 防按钮互换时卡在缩放态；来源不加入 `rootActionsDisabled`，空库仍可点击循环全部/本地/云端并弹 Toast；保留来源筛选脉冲、排序翻转、管理/全选 180ms 互换与各禁用规则。验证：`devecocli check arkts` 2 files 0 errors；`scripts/gate.ps1` 日志 `.ai/evidence/gate-playall-press.log` 显示 check arkts 470 files 0 errors / lint Errors 0（17 warning、1 suggestion 基线）/ Build completed successfully (exitCode=0) / Static gates passed（该次外层 `*>` 重定向因新启动的 hvigor daemon 继承输出句柄导致命令等待 EOF，日志实际已完成，后续避免/注意）；全量单测 640/640（TEST_EXIT=0，`unit-playall-press.log`）。未做真机 UI 复测（人工验证：歌曲/歌单/详情页按下来源、排序、管理及管理态全选均无按压背景且 0.9 缩放回弹；来源循环切换与空库可点、排序面板/翻转、进出管理与全选互换正常且不卡缩放；其他 TapButton 按钮不受影响）；尚未 git commit。
- 2026-12-19 网格管理态释放收藏按钮宽度并保留行高：`SongCard.ets` 收藏按钮渲染条件改为 `showFavorite && showActions && !selectable`，管理态不再渲染隐藏的 `FavoriteButton`（删除其 `Visibility.Hidden`/`enabled(false)`/`hitTestBehavior(None)`/`accessibilityLevel('no')` 占位属性，恢复普通按钮属性），副标题文字占满整行不再提前截断；新增 `subtitleMinHeight()`（`showFavorite && (showActions || selectable) ? ACTION_SIZE(28) : 0`）用于副标题 Row 的 `.constraintSize({ minHeight: ... })`，使普通态与管理态歌名/歌手间距和卡片总高度一致，大字体随文字行高自动增高；无收藏能力/不可选卡片（如 NAS）minHeight=0 保持原布局。验证：`devecocli check arkts` SongCard 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 640/640。未做真机 UI 复测（人工验证：网格管理态副标题占满整行右侧无空白，普通态收藏按钮可见可点；普通/管理态歌名到歌手间距、卡片高度与行间距一致；NAS 等其他卡片及大字体/英文/横屏布局正常）；尚未 git commit。
- 2026-12-19 对齐网格管理态复选框与更多按钮位置：`SelectOverlay.ets` 移除绝对定位 `overlayX()/position({x: coverSize - overlaySize - OVERLAY_MARGIN, y: OVERLAY_MARGIN})` 与 `coverSize` 参数，改为与 `SongCard.MoreButton` 相同的 `Stack({ alignContent: Alignment.TopEnd }) + .margin(OVERLAY_MARGIN=8)` 定位，并为官方 `Checkbox` 增加 `.padding(0)` 清除默认内边距（宽度仍取 `overlaySize`，SongCard 传 27；保留 select/selectedColor/unselectedColor/shape(CIRCLE)/hitTestBehavior(None)/accessibilityLevel('no')）；`SongCard` 调用去 `coverSize`；`CollectionCard` 封面 `Stack()` 改为 `Stack({ alignContent: Alignment.TopEnd })`、`SelectOverlay` 调用去 `coverSize`（默认 32vp 居右上角内缩 8vp；`CloudStateBadge` 绝对 position 不受影响）。验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 640/640。未做真机 UI 复测（人工验证：歌曲网格普通态更多按钮与进入管理态后复选框完全重合、位置无跳动，选中/点击切换正常；歌单网格管理态复选框仍在封面右上角；列表勾选框与副标题布局无回归）；尚未 git commit。
- 2026-12-19 播放全部旁来源/排序/管理（全选）按钮不可用时置灰常驻：`PlayAllHeader.ets` 将 `showSource`/`showManage` 语义用作可用性（注释更新）；新增 `sourceDisabled()`（`!showSource || manageMode`）与 `manageDisabled()`（`!showManage || rootActionsDisabled || manageMode`）；来源去掉 `showSource && !manageMode` 条件渲染，改为常驻 `TapButton` 并增加 `dimColor: Theme.TEXT_3` + `disabled: sourceDisabled()`；管理/全选去掉外层 `showManage || manageMode` 与内层 `showManage` 条件，两个按钮常驻同一 40vp 命中区，管理按钮 `disabled` 改用 `manageDisabled()`（`dimColor` 保留），管理态仍以透明度/缩放与全选互换；排序保持常驻与现有 `disabled: rootActionsDisabled`/`dimColor` 不变；进入/退出置灰统一由 `TapButton.@Monitor('disabled')` 的 200ms `Theme.EASE` 动画驱动（图标颜色交叉淡入 + 透明度 0.4↔1），按钮常驻确保切页不丢动画；来源空库仍按此前约定保持可点击。验证：`devecocli check arkts` PlayAllHeader 0 errors；`scripts/gate.ps1` exit 0（check arkts 470 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 640/640。未做真机 UI 复测（人工验证：各标签页切换时来源/管理按钮不消失、位置稳定，不可用标签页置灰禁用且切回可用页平滑恢复；详情页与空库按可用性置灰/恢复；进入退出管理态来源平滑置灰、管理与全选互换正常且整行不跳动）；尚未 git commit。
- 2026-12-19 专辑/歌手/文件夹根分类支持来源筛选：`IndexListPresenter.ets` 新增 `modeAppliesSourceFilter()`（`SONGS/ARTISTS/ALBUMS/FOLDERS`）与 `songsForMode(mode, applySource)`（云不可用仍统一隐藏 cloudOnly；云可用且支持来源的模式应用 `applySourceFilter`；歌单/NAS 不按歌曲来源过滤），`filteredSongs(mode)` 改用 `songsForMode(mode,true)`，`buildGroups(mode, applySource = true)` 支持传 `false` 取未按来源过滤的完整分组（根列表/索引/播放全部仍用默认 true）；`IndexAssembly.ets` 的 `showSource` 根页条件扩展为 `SONGS/ALBUMS/ARTISTS/FOLDERS && cloudSourceFilterAvailable`（NAS 仍 false，详情非 NAS 不变）；`IndexBrowseController.ets` 的 `currentGroup()` 与 `groupExists()` 改用 `buildGroups(mode,false)`，保证分类详情页基础歌曲完整并由既有 `IndexDetailPresenter` 应用来源筛选/展示来源空态；`IndexListPresenter.test.ets` 将旧用例改为 `applies_source_filter_to_song_and_category_roots` 并新增 `build_groups_for_detail_ignores_source_filter`、`group_root_play_all_respects_source_filter`、`cloud_unavailable_hides_cloud_songs_in_category_roots`。另记录并解决 gate 卡住：`powershell ... *> log`/`hvigorw ... *> log` 在新建 hvigor daemon 时因 PowerShell 管道捕获输出被 daemon 继承写端等待 EOF 而挂起（日志实际已完成），改用 `cmd /c "... > log 2>&1"` 直接文件句柄重定向可立即返回且 `$LASTEXITCODE` 有效（已写入 `.ai/lessons.md`）。验证：`devecocli check arkts` 4 files 0 errors；`scripts/gate.ps1`（cmd 重定向）exit 0（check arkts 470 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（Success 643 / Failure 0 / Error 0，新增 3 条）。未做真机 UI 复测（人工验证：云可用时专辑/歌手/文件夹根页来源按钮可点并循环全部/本地/云端，根分组列表/索引/播放全部数量与内容随来源过滤；筛选后无匹配分组显示来源空态并可显示全部来源；分类详情页切换来源仍正常显示过滤结果或来源空态；歌单/NAS 根页来源仍置灰、云不可用只显示本地且来源置灰）；尚未 git commit。
- 2026-12-19 音乐文件夹面板改版（SettingsFolderSheet，待真机/模拟器 UI 验收）：仅改 `entry/src/main/ets/pages/settings/SettingsSheets.ets` 的 `SettingsFolderSheet` 区域及中英文案资源。删除 `SettingsFolderSongCount` 徽标组件与 `TapButton` import/旧常量，改为 `liveFolderCount(uri)`（同步中 base+added）/`totalSongCount`/`folderSummary`（`I18n.plural('folder_count')` + `' · '` + `I18n.plural('song_count_short')`）/`syncProgressLabel`（复用原 `syncing_progress`/`syncing`/`sync_song_progress` 逻辑）。布局：非空时 Column 内依次为 40vp 概览行（左：空闲 F_AUX/TEXT_3 文件夹数·曲目数、同步中 F_SECONDARY/ACCENT 进度文案；右：官方 Button Capsule 文字「同步全部」40vp 高、`canSyncAll` 守卫禁用+0.4 opacity）、List（`layoutWeight(1)`、卡片间距 12）、说明行、单一全宽 40vp ACCENT 胶囊「添加文件夹」纯文字；空态仅渲染 `EmptyStateView`（icon folder / no_music_folders / actionLabel add_music_folder，onAction 走 `addMusicFolder` + `folderActionsEnabled` 守卫）。卡片：16vp 内边距、R_CARD、CARD_SOLID、WHITE_06 描边（同步中 STROKE_ACCENT）、原阴影；上半区 40×40 R_THUMB WHITE_06 图标底 + Icon(folder 22 TEXT_2)、名称单行省略且移除右侧徽标、第二行路径 TEXT_3 + `' · '` + 曲目数 TEXT_2（路径 `layoutWeight` 截断；同步且 scanned>0 时仍显示 `sync_song_progress` ACCENT）、右侧同步文字按钮（`sync_action_short`，`sync_this_folder` 无障碍）与 40×40 trash 图标按钮（TEXT_3）；同步中操作区改为 40×40 Theme.ACCENT LoadingProgress，同步文字按钮隐藏、trash 禁用淡出；1vp WHITE_06 分隔线上下各 12vp；自动同步行 36vp 与 Toggle(ACCENT)/原 a11y/onChange 保留。base/en_US `string.json` 各新增 `sync_action_short`（同步/Sync）与 `folder_auto_sync_hint`（开启自动同步后… / With auto-sync on…）。SheetScaffold 全部参数、`SettingsFolderSheet` 签名、`syncMusicFolder`/`syncAllMusicFolders`/`setFolderAutoSyncEnabled`/`addMusicFolder`/`confirmRemoveFolder` 分支与术语（同步/自动同步/同步全部）保持不变；无参考稿色值。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-music-folders-panel.log`）exit 0（check arkts 470 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（Success 643 / Failure 0 / Error 0，`.ai/evidence/unit-music-folders-panel.log`）。未做 UI 自动化/真机验收（人工验证：设置→存储→音乐文件夹，空/1/多个文件夹，深/浅色、中/英文、长名称/路径、大字体、横屏/平板；概览汇总与实时曲目数、同步中概览进度与按钮禁用、单卡 loading/描边/操作禁用、添加/同步/同步全部/自动同步/移除原分支、说明行换行与单一主按钮、旧徽标/圆底 refresh/close 消失；注：`EmptyStateView` 动作按钮在 `isImporting` 时仅由 onAction 守卫阻止触发，不视觉置灰）；尚未 git commit。
- 2026-12-19 音乐文件夹卡片曲目数与名称同行：`entry/src/main/ets/pages/settings/SettingsSheets.ets` 的 `SettingsFolderSheet.FolderRow` 信息区第一行改为 `Row`：文件夹名（`F_LIST_TITLE`/`TEXT_1`、`layoutWeight(1)` 单行省略）+ 固定 `META_SEPARATOR`（`F_AUX`/`TEXT_3`）+ 曲目数 `I18n.plural('song_count_short', liveFolderCount(uri))`（`F_AUX`/`TEXT_2`，保留同步中 `base+added` 实时口径）；第二行非进度分支仅保留路径 `Text(folderPathLabel)`（`F_AUX`/`TEXT_3`、占满整行单行省略），移除路径旁分隔符与曲目数；同步中 `folderSyncScanned > 0` 的 `sync_song_progress`（`F_AUX`/`ACCENT`）分支、概览行、操作区、自动同步行、空态与底部按钮不变，未新增资源/常量。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-folder-title-count.log`）exit 0（check arkts 470 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（Success 643 / Failure 0 / Error 0，`.ai/evidence/unit-folder-title-count.log`）。未做真机 UI 验收（人工验证：每张卡片第一行显示「文件夹名 · N 首」、第二行仅路径；长名称/英文/大字体下名称优先省略且 `· N 首` 完整保留、路径单行省略；同步中曲目数实时变化与进度文案正常；深浅色与概览/操作/空态无回归）；尚未 git commit。
- 2026-12-19 NAS 连接管理面板全视图悬浮半透明页头：`entry/src/main/ets/pages/settings/SettingsSheets.ets` 的 `SettingsNasSheet` 由 `SheetScaffold` 改为与设置主页一致的三层 `Stack`（`ContentLayer` zIndex 0：`WebDavContentView(topInset: headerOverlayHeight())` + `linearGradientBlur(VisualLevel.glassBlur(), headerBlurOptions())` + 实测 `viewportHeightVp`；`HeaderFade` zIndex 1：`Theme.BG_TOP_STRONG(0)→Theme.BG_TOP_SOFT(0.55)→Theme.TRANSPARENT(1)` + `HitTestMode.None`；`OverlayHeader` zIndex 2：`SheetHeader(title/titleMarquee/bottomGap 0/showBack/showClose:false)` + 顶部 `SHEET_TOP_PADDING`、左右 `SHEET_SIDE_PADDING`、底部表单 0/其余 `SHEET_HEADER_BOTTOM_GAP_LARGE` + 实测 `headerHeightVp`），`@Monitor('controller.view')` 重置页头高度兜底；保留原底部 padding 公式（表单 `16 + bottomInset`、其余 `bottomInset`，`bottomInset` 保留表单键盘高度分支）；新增本地模糊常量/helpers（与 `SettingsPage` 同公式与数值）及 `SheetHeader`/`VisualLevel`/`SHEET_SIDE_PADDING`/`SHEET_TOP_PADDING` imports。`WebDavContentView` 新增 `@Param topInset=0` 并透传给 `WebDavConnectionListView`（顶部占位 `ListItem` 高度=topInset 随列表滚动，空态容器 `padding.top=topInset`）、`NasProtocolChooserView`（滚动内容 `top: 12 + topInset`）、`WebDavConnectionFormView`（滚动内容 `top: 12 + topInset`）；默认 0 保持 `WebDavImportSheet` 导入流程及其他调用方原布局。`SettingsPage`/Theme/业务逻辑/文案资源未改。验证：`devecocli check arkts` 5 files 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-nas-header-overlay.log`）exit 0（check arkts 470 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（Success 643 / Failure 0 / Error 0，`.ai/evidence/unit-nas-header-overlay.log`）。未做 UI 自动化/真机验收（人工验证：设置→存储→NAS连接管理列表/协议选择/添加编辑表单页头悬浮半透明，内容滚动穿过页头模糊渐隐、静止时内容起点与旧版一致；返回/标题切换/动画/表单键盘避让/测试保存/删除/下拉刷新正常；深浅色、英文、大字体、横屏/平板；导入流程 WebDAV 面板与其他设置二级面板无回归；若表单 linearGradientBlur 异常或刷新图标被页头遮挡按方案风险项回退）；尚未 git commit。
- 2026-12-19 NAS 根列表贴底 + 添加连接按钮悬浮，添加连接页去底部净空：`entry/src/main/ets/pages/settings/SettingsSheets.ets` 的 `SettingsNasSheet` 新增 `floatingActionBottomInset()`（`safeBottom + SETTINGS_SHEET_BOTTOM_PADDING(12)`）并传入 `WebDavContentView`；`contentBottomPadding()` 对列表/协议选择视图返回 0（去掉外层 `safeBottom+12` 净空，列表/Scroll 延伸至屏幕底部），表单视图保持 `NAS_FORM_BOTTOM_PADDING(16)+bottomInset()` 与键盘避让不变。`WebDavContentView.ets` 新增 `@Param floatingActionBottomInset=0`（默认 0 保持 `WebDavImportSheet` 导入流程原布局）并透传列表。`WebDavConnectionListView.ets` 新增 `FLOATING_ACTION_TOP_GAP=12`、`floatingActionBottomInset`、`isFloatingAction()`、`floatingListBottomSpacer()`（`inset + ACTION_BUTTON_HEIGHT(42) + 12`）；列表末尾追加同高占位 `ListItem` 使最后一项可滚动到悬浮按钮上方；空态容器 `padding.top=topInset`、`padding.bottom=spacer` 在页头与按钮之间居中；根布局改为 `Column` 内 `Stack({ alignContent: Alignment.Bottom })` 包裹原列表 `Stack`（height 100%），悬浮模式在 Stack 内叠加 `Column { BottomActions() }.width('100%').padding({ bottom: floatingActionBottomInset }).hitTestBehavior(HitTestMode.Transparent)` 且不再在列流中放按钮，非悬浮模式仍在列表下方正常占位；按钮样式/无障碍/`startChooseProtocol()` 未改，协议选择/表单内容组件未改。验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-nas-floating-add.log`）exit 0（check arkts 470 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 既有基线；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（Success 643 / Failure 0 / Error 0，`.ai/evidence/unit-nas-floating-add.log`）。未做 UI 自动化/真机验收（人工验证：NAS连接管理根列表滚动区域/内容贴屏幕底，无固定底部空白；「添加连接」按钮悬浮在列表底部安全区上方 12vp、列表滚动经过其下方且按钮可点；多条连接滚到底最后一条完整位于按钮上方约 12vp；注：滚动内容末尾仍保留原 12vp 间距；无连接/少连接空态在页头与按钮间居中；添加连接协议选择页 Scroll 延伸至屏幕底部、外层净空消失且滚动模糊正常；表单底部/键盘避让与导入流程 WebDAV 面板按钮占位无回归；深浅色/英文/大字体/横屏/平板）；尚未 git commit。
- 2026-12-19 播放列表面板悬浮半透明页头 + 右下角悬浮按钮：仅改 `entry/src/main/ets/pages/index/sheets/QueueSheet.ets`。移除 `SheetScaffold/SheetPadPreset` 与 `TapButton` 导入，新增 `SheetHeader`、`VisualLevel`、`Icon` 及 `SHEET_SIDE_PADDING/SHEET_TOP_PADDING` 导入；新增本地页头模糊常量（与设置主页/NAS 一致）及 `headerHeightVp`、`headerOverlayHeight()`、`viewportHeight()`、`headerBlurFraction()`、`headerBlurOptions()`；`QueueContent` 空态 Column 改为 height 100% + padding top headerOverlayHeight，List 改为 width/height 100% + `.contentStartOffset(headerOverlayHeight)` + `.contentEndOffset(QUEUE_FLOATING_ACTION_CLEARANCE)`（44+20+12=76，不增加前置 ListItem 保持 LazyForEach 索引与 `scrollToCurrentOnOpen` 的 `scrollToIndex`）；新增 `ContentLayer`（左右 SHEET_SIDE_PADDING、`linearGradientBlur(VisualLevel.glassBlur(), headerBlurOptions())`）、`HeaderFade`（`BG_TOP_STRONG(0)→BG_TOP_SOFT(0.55)→TRANSPARENT(1)`、HitTestMode.None）、`OverlayHeader`（`SheetHeader` title play_queue_title/subtitle queue_count/bottomGap 0/actionColor TEXT_1/onClose + 顶部 18、左右 20、底部 12 padding + onAreaChange 实测高度）；`build()` 为 `Stack(Alignment.Top)` 叠加内容/遮罩/页头/悬浮按钮，`.height(headerOverlayHeight()+listHeight)` 保持 FIT_CONTENT 总高；`SaveAction`/`ClearAction` 改为官方 `Button({ type: ButtonType.Circle, stateEffect: true })` 44×44、padding 0、图标 18，分别 `Theme.ACCENT`/`Theme.DANGER` 不透明实心圆 + `Theme.ON_ACCENT` 图标（保留 `save_to_playlist`/`clear_queue` 无障碍与 `onSaveToPlaylist`/`confirmClearQueue` 回调）；删除 `HeaderActions`，新增 `FloatingActionsLayer` Row 水平排列（保存左、清空右；在线或空队列不显示保存，清空始终显示沿用旧规则），`.position({ right: 20, bottom: 20 }).zIndex(3)` 直接右下角悬浮（不覆盖整屏命中区）。`@Param/@Event` 签名、`SheetHostView`/`IndexSheetPresenter`/常量/文案/Theme/业务逻辑未改。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-queue-overlay-fab.log`）exit 0（check arkts 470 files 0 errors；lint Errors 0 / 18 warning / 2 suggestion——其中 QueueSheet 新增 1 条 `hp-arkui-use-reusable-component` warning 与 1 条 `hp-arkui-set-cache-count-for-lazyforeach-grid` suggestion，为既有 LazyForEach/SongActionRow 模式性能提示；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（Success 643 / Failure 0 / Error 0，`.ai/evidence/unit-queue-overlay-fab.log`）。未做 UI 自动化/真机验收（人工验证：播放列表页头标题+「共 N 首」+关闭悬浮半透明，列表滚过页头模糊渐隐、静止时首项在页头下方、面板总高度与旧版一致；本地非空右下角水平显示绿色保存到歌单圆按钮与红色清空播放列表圆按钮，均为不透明实心圆+白图标、样式/点击/弹窗正常；多首滚动到底末项可滚到按钮上方约 12vp、按钮周围空白不阻挡列表滚动/行点击、打开自动定位当前歌曲仍可见；在线仅显示红色清空且靠右、空队列显示空态与清空按钮（沿用旧规则）；深浅色/英文/大字体/紧凑屏/横屏/平板；若 contentStartOffset 异常或 linearGradientBlur 空白/卡顿按方案回退）；尚未 git commit。
- 2026-12-19 「加入歌单」面板悬浮半透明页头 + 去掉底部净空：仅改 `entry/src/main/ets/pages/index/sheets/PlaylistPickerSheet.ets`。移除 `SheetScaffold/SheetPadPreset` 导入，新增 `SheetHeader`、`VisualLevel`、`SHEET_SIDE_PADDING`、`SHEET_TOP_PADDING` 导入；新增本地页头模糊常量（与设置主页/NAS/播放列表一致）、`headerHeightVp/viewportHeightVp`、`headerOverlayHeight()`（兜底 `SHEET_TOP_PADDING + Theme.HIT_SIZE`，底部 gap 0）、`headerBlurFraction()`、`headerBlurOptions()`；`PickerContent` 的 `List` 移除 `.margin({ top: SHEET_SECTION_GAP })`，改为 `.width('100%').layoutWeight(1).contentStartOffset(this.headerOverlayHeight() + SHEET_SECTION_GAP)`（静止首行位置与旧版 `18+40+12` 等价，滚动穿过页头）；`ContentLayer` 高度 100%、左右 `SHEET_SIDE_PADDING`、**无底部 padding**（去掉 `STANDARD` presetBottom 28vp 净空）、`linearGradientBlur(VisualLevel.glassBlur(), headerBlurOptions())` + `onAreaChange` 实测视口高；`HeaderFade` 为 `Theme.BG_TOP_STRONG(0)→Theme.BG_TOP_SOFT(0.55)→Theme.TRANSPARENT(1)` + `HitTestMode.None`；`OverlayHeader` 使用 `SheetHeader(add_to_playlist / selected_song_count / showBack / bottomGap 0 / 默认 showClose true / onBack / onClose)` + 顶部 `SHEET_TOP_PADDING`、左右 `SHEET_SIDE_PADDING`、底部 0 + `onAreaChange` 实测页头高度；`build()` 改为 `Stack({ alignContent: Alignment.Top })` 叠加 ContentLayer/HeaderFade/OverlayHeader，`.width('100%').height('100%')`（保留原 fillHeight 语义）。`@Param/@Event` 签名、新建歌单行/歌单行/无障碍/ForEach key、`SheetHostView`、`IndexSheetPresenter` 的 PLAYLIST_PICKER 高度策略（MEDIUM/紧凑屏 LARGE）、文案资源、Theme、业务逻辑未改。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-playlist-picker-overlay.log`）exit 0（check arkts 470 files 0 errors；lint Errors 0 / 18 warning / 2 suggestion 既有基线含 QueueSheet 两条性能提示；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（Success 643 / Failure 0 / Error 0，`.ai/evidence/unit-playlist-picker-overlay.log`）。未做 UI 自动化/真机验收（人工验证：加入歌单页头「加入歌单」+已选数量副标题+返回/关闭正常，页头悬浮半透明、歌单列表滚过页头模糊渐隐、静止首行在页头下方 12vp、页头不穿透；底部 28vp 净空消失、列表延伸至面板底部，少/多歌单滚动到底末行完整可见；新建歌单往返、点选歌单加歌、返回歌曲菜单/播放列表、关闭、歌单增删/改名/曲目数刷新正常；普通设备 MEDIUM/紧凑屏 LARGE 高度与旧版一致；深浅色/英文/大字体/横屏/平板；若 contentStartOffset 或 linearGradientBlur 异常按方案回退）；尚未 git commit。
- 2026-12-19 「加入歌单」列表显示歌单封面：仅改 `entry/src/main/ets/pages/index/sheets/PlaylistPickerSheet.ets`。新增 imports `CoverArt`、`firstCoverPath`、`FAVORITE_PLAYLIST_ID`；常量 `PLAYLIST_COVER_SIZE=40`、`FAVORITE_HEART_SIZE=22`；新增 `isFavoritePlaylist(playlist)`、`playlistCover(playlist)`（收藏返回 `''`，普通歌单 `firstCoverPath(vm.playlistSongs(playlist.id))`，与 `IndexDetailPresenter.playlistSummary` 同口径；空歌单/无封面返回 `''` 由 `CoverArt` 默认占位）与 `PlaylistLeading` builder：收藏行 `Theme.WHITE_08` 40vp 圆底 + `Theme.ACCENT` `heart-fill` 22vp（与 `CollectionRow` 一致），普通歌单 `CoverArt(path, dimension:40, radius:20, version: vm.coverVersion, revealAnimation:false, deferLoad:true)` + `hitTestBehavior(None)` + `accessibilityLevel('no')`；`ForEach` 歌单行 `Row({ space:10 })` 内原 `Icon({ name:'playlist' })` 替换为 `this.PlaylistLeading(playlist)`。行高 `SHEET_ACTION_ROW_HEIGHT(54)`、名称/右侧曲目数、整行无障碍文本/描述/角色/分组、`onPick`、`ForEach` key、「新建歌单」行加号、悬浮半透明页头与无底部净空布局全部保持不变；未改 `@Param/@Event`、资源、Theme、ViewModel/Service。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-playlist-picker-cover.log`）exit 0（check arkts 470 files 0 errors；lint Errors 0 / 18 warning / 2 suggestion 既有基线含 QueueSheet 两条性能提示；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（Success 643 / Failure 0 / Error 0，`.ai/evidence/unit-playlist-picker-cover.log`）。未做 UI 自动化/真机验收（人工验证：打开加入歌单，普通歌单行左侧 40vp 圆形首曲封面、空歌单/无封面显示默认占位、「我的收藏」显示白底绿心圆形图标、「新建歌单」仍为绿色加号；名称/曲目数/行高不变、长名称省略、封面不挤压文本；歌单增删/首曲变化后重新打开或刷新封面更新、滚动无明显闪烁；整行点击/新建歌单/返回关闭/悬浮页头/无底部净空/深色浅色/英文/大字体/横屏平板回归）；尚未 git commit。
- 2026-12-19 修复网格管理模式复选框尺寸（仅网格布局）：根因为 `SongCard` 显式传 `SelectOverlay.overlaySize: Theme.BADGE_SIZE_CARD(27)`，而 `CollectionCard` 未传，走 `SelectOverlay` 默认常量 `OVERLAY_SIZE=32`，导致歌单等集合网格管理态复选框比歌曲网格/更多按钮大 5vp。仅改 `entry/src/main/ets/components/SelectOverlay.ets`：删除 `OVERLAY_SIZE=32`，`@Param overlaySize` 默认值改为 `Theme.BADGE_SIZE_CARD`（27vp）并更新注释；保留 `OVERLAY_MARGIN=8`、官方 `Checkbox` 的 `select/selectedColor(ACCENT)/unselectedColor(TEXT_1)/shape(CIRCLE)/width/height(overlaySize)/padding(0)/margin(8)/hitTestBehavior(None)/accessibilityLevel('no')` 与 TopEnd 定位不变。`CollectionCard`（歌单/专辑/歌手/文件夹/NAS 集合网格）自动统一为 27vp；`SongCard` 显式传参保持原样；列表模式 `CollectionRow`/`SongRow`/`CloudAudioSheet` 的 24vp 复选框未动。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-grid-checkbox-size.log`）exit 0（check arkts 470 files 0 errors；lint Errors 0 / 18 warning / 2 suggestion 既有基线；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（Success 643 / Failure 0 / Error 0，`.ai/evidence/unit-grid-checkbox-size.log`）。未做 UI 自动化/真机验收（人工验证：歌单页切网格进入管理态，复选框直径 27vp 与歌曲网格管理态复选框/更多按钮一致、右上角内缩 8vp 对齐、圆框与勾选态居中无裁切；专辑/歌手/文件夹/NAS 集合网格同步一致；收藏歌单管理态仍无复选框并置灰；勾选/取消/全选/退出管理恢复正常；列表布局 24vp 复选框与深浅色/英文/大字体无回归）；尚未 git commit。
- 2026-12-19 统一各标签页网格卡片行高（以歌曲网格为准）：根因为网格封面宽/间距/`GRID_ROW_GAP=16` 已一致，但 `SongCard` 副标题行含 28vp 收藏按钮并保留 minHeight 28（14fp 文字），而 `CollectionCard`（歌单/专辑/歌手/文件夹/NAS）副标题仅 12fp 且无最小行高，歌曲网格每行约高 10~12vp。改动：`common/LayoutConstants.ets` 新增导出 `CARD_SUBTITLE_ROW_MIN_HEIGHT=28`、`CARD_SUBTITLE_LINE_HEIGHT=20`（fp）；`components/SongCard.ets` 导入新常量、`ACTION_SIZE = CARD_SUBTITLE_ROW_MIN_HEIGHT`（收藏按钮仍 28vp）、`subtitleMinHeight()` 恒返回 28（覆盖正常/管理/无收藏能力如 NAS 歌曲）、副标题 Text 加 `.lineHeight(CARD_SUBTITLE_LINE_HEIGHT)`；`components/CollectionCard.ets` 将副标题 `Text` 包进 `Row`（`width 100%`、`constraintSize minHeight 28`、`alignItems Center`、`margin top CARD_SUBTITLE_GAP`），Text 保留 `F_AUX/TEXT_3` 单行省略并加 `layoutWeight(1)` 与 `.lineHeight(CARD_SUBTITLE_LINE_HEIGHT)`。两类卡片副标题行默认均为 28vp，大字体下按 `max(28, 20*fontScale)` 同步增高；列数/封面宽度/行间距、列表布局 `SongRow`/`CollectionRow`、`AddPlaylistTile`、`GridSurface`、点击/收藏/多选/无障碍未改。验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1`（cmd 重定向 `.ai/evidence/gate-grid-row-height.log`）exit 0（check arkts 470 files 0 errors；lint Errors 0 / 18 warning / 2 suggestion 既有基线；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（Success 643 / Failure 0 / Error 0，`.ai/evidence/unit-grid-row-height.log`）。未做 UI 自动化/真机验收（人工验证：曲库网格下歌曲/歌单/专辑/歌手/文件夹/NAS 各标签页首行起点、卡片底部与行间距完全一致，切标签不再跳动；非歌曲标签页集合卡片副标题在 28vp 行内垂直居中、底部约多 10vp 留白；歌曲卡片正常/管理态及无收藏能力卡片同高，收藏按钮仍 28vp 可点；详情网格与根页一致；大字体/英文同步增高、深色浅色/横屏平板正常；列表布局/新增磁贴/滚动恢复无回归）；尚未 git commit。
- 2026-12-19 取消 4 个半模态面板顶部颜色渐变遮罩（保留模糊）：删除 `SettingsPage` 的 `SettingsHeaderFade` 调用与 Builder（`@Builder` 中 `BG_TOP_STRONG→BG_TOP_SOFT→TRANSPARENT` 遮罩）；`SettingsNasSheet`（`SettingsSheets.ets`）删除 `HeaderFade` Builder、Stack 调用与 `NAS_HEADER_FADE_MID_STOP`；`QueueSheet` 删除 `HeaderFade` Builder、Stack 调用与 `QUEUE_HEADER_FADE_MID_STOP`；`PlaylistPickerSheet` 删除 `HeaderFade` Builder、Stack 调用与 `PICKER_HEADER_FADE_MID_STOP`。保留内容层 `linearGradientBlur(VisualLevel.glassBlur(), headerBlurOptions())`、`OverlayHeader`/`SheetHeader`（zIndex 2）、`contentStartOffset/contentEndOffset` 避让、Queue 悬浮按钮层；不动 `LibraryPageView` 与 `Background` 顶部渐变遮罩及 `Theme.BG_TOP_STRONG/BG_TOP_SOFT` 令牌；测试目录无引用。验证：`devecocli check arkts` 4 files 0 errors；grep `HeaderFade|HEADER_FADE` 0 匹配；`scripts/gate.ps1`（`.ai/evidence/gate-remove-header-fade.log`）exit 0（check arkts 470 files 0 errors；lint Errors 0 / 18 warning / 2 suggestion 既有基线；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（`.ai/evidence/unit-remove-header-fade.log`）。未做 UI 自动化/真机验收（人工验证：设置主页/设置→NAS/播放队列/加入歌单滚动时顶部仅模糊无颜色渐变压暗或提亮；页头可读与点击正常；其余无模糊面板和主页顶部遮罩不变）；尚未 git commit。
- 2026-12-19 半模态右上角关闭按钮改中灰圆底 + 纯白图标（用户确认范围为所有半模态，色调为中灰半透明圆底 + 纯白图标）：`common/Theme.ets` 在 `WHITE_08` 后新增固定令牌 `SHEET_CLOSE_BG = 'rgba(128,128,128,0.55)'`（深/浅色共用，不参与 `applyMode()`）；`components/SheetHeader.ets` 关闭按钮 `TapButton` 改为 `bg: Theme.SHEET_CLOSE_BG`、`color: Theme.ON_ACCENT`（纯白 ×）、`useMaterial: false`（不再被 `Immersive.chrome()` 覆盖圆底）、`blurBackdrop: false`（纯灰平底无额外背板模糊/光晕），保留 `hitSize: Theme.HIT_SIZE(40)`、`iconSize`、无障碍标签、`onTap` 与默认按压态；返回按钮仍 `bg: Theme.WHITE_08` + `color: actionColor` + 系统材质不变。共用 `SheetHeader` 一次覆盖设置主页/设置二级（屏蔽名单/音乐文件夹/云音频）/导入/排序/速度/创建歌单/歌曲操作/歌曲信息/专辑与歌手/分组歌曲/编辑歌单/歌词应用/上传目标/上传 NAS/WebDAV 导入/加入歌单/播放队列全部关闭按钮；NAS 连接管理面板仅返回无关闭按钮不受影响。验证：`devecocli check arkts` 2 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-close-button-bg.log`）exit 0（check arkts 470 files 0 errors；lint Errors 0 / 18 warning / 2 suggestion 既有基线；build SUCCESSFUL；encoding 586 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（`.ai/evidence/unit-close-button-bg.log`）。未做 UI 自动化/真机验收（人工验证：深浅色下所有带关闭按钮的半模态右上角均为中灰半透明圆底 + 纯白 ×，40vp 热区点击/按压/关闭正常；返回按钮不变；NAS 面板无关闭按钮不受影响）；尚未 git commit。
- 2026-12-19 关闭按钮圆底改为不透明：`common/Theme.ets` 的 `SHEET_CLOSE_BG` 由 `rgba(128,128,128,0.55)` 改为 `#808080`（不透明中灰，明暗共用；`SheetHeader` 关闭按钮仍 `useMaterial: false`、`blurBackdrop: false`、图标 `Theme.ON_ACCENT` 纯白）。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-close-button-bg-opaque.log`）exit 0（470 files 0 errors；lint Errors 0 / 18 warning / 2 suggestion 基线；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（`.ai/evidence/unit-close-button-bg-opaque.log`）。未做 UI 自动化/真机验收（人工验证：所有半模态关闭按钮圆底为实心 #808080 无透底，深浅色与各种模糊背景下颜色一致、白 × 清晰）；尚未 git commit。
- 2026-12-19 关闭按钮圆底改为 `#2B2F32`：`common/Theme.ets` 的 `SHEET_CLOSE_BG` 由 `#808080` 改为 `#2B2F32`（不透明深灰，明暗共用；`SheetHeader` 关闭按钮仍纯白 `Theme.ON_ACCENT` ×、`useMaterial: false`、`blurBackdrop: false`）。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-close-button-bg-2b2f32.log`）exit 0（470 files 0 errors；lint Errors 0 / 18 warning / 2 suggestion 基线；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 643/643（`.ai/evidence/unit-close-button-bg-2b2f32.log`）。未做 UI 自动化/真机验收（人工验证：所有半模态关闭按钮圆底为实心 #2B2F32、无透底，白 × 清晰）；尚未 git commit。
- 2026-12-19 删除歌曲确认框动态文案：新增 `common/DeleteSongDialogText.ets` 的 `deleteSongMessageKey(single, hasOwnedAudioCopy, deleteCloud)`（单/多选 × 自有副本 × 云端删除返回 8 个 key 之一）；`SelectionActionHost` 新增 `ownedAudioCopyCount(ids)`，由 `PlayerViewModel.ownedAudioCopyCount` 用 `Set` 单次遍历 `this.songs`、按 `!song.cloudOnly && cache.data.songs.isOwnedAudioPath(song.filePath)` 统计自有音频副本数，`IndexAssembly.buildSelectionActionHost` 接入；`SelectionActionController.confirmDelete` 同时按 `hasOwnedCopy` 与 `cloudWarning` 选择文案。`base`/`en_US` 的 `string.json` 与 `plural.json` 更新 `delete_song_message_one/many_local/cloud` 并新增 `_owned` 4 个 key：不再写“不会删除设备上的音乐文件”，明确应用内音频副本会清理、原始音乐文件不删除、云同步开启时删除云端记录和云端音频。新增 `DeleteSongDialogText.test.ets` 8 条并注册 `List.test.ets`。验证：`devecocli check arkts` 6 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-delete-dialog-text.log`）exit 0（check arkts 471 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 基线；build SUCCESSFUL；encoding 588 files 0 U+FFFD；invalidation 471 files/schema/silent catch/V1-V2 全过）；全量单测 651/651（`Tests run: 651, Failure: 0, Error: 0, Pass: 651`，新增 8 条全部 Success，`.ai/evidence/unit-delete-dialog-text.log`）。未做真机 UI 验收（人工验证：NAS 下载歌曲单删提示清理应用内音频副本；云端拉取歌曲云同步开/关分别提示删除云端记录与云端音频/仅清理应用内副本；Picker 等外部原文件歌曲仍提示仅从曲库移除；多选混合歌曲与英文界面文案正确、无“不会删除设备上的音乐文件”）；尚未 git commit。
- 2026-12-19 歌曲信息“文件路径”行跑马灯：`components/SongInfoSheet.ets` 在 `InfoRow` 后新增 `InfoMarqueeRow(label, value)` Builder（保留标签固定宽、值 `layoutWeight(1)`、右对齐、`copyOption(LocalDevice)`、上下 `INFO_ROW_PADDING` 与 `accessibilityText/Group/Level`，值 Text 改为 `maxLines(1)` + `TextOverflow.MARQUEE` + `.marqueeOptions({ start: true, fadeout: true })`，与标题跑马灯一致），`build()` 中本地歌曲 `info_file_path` 行由 `InfoRow` 改为 `InfoMarqueeRow`；NAS 远端路径/歌词来源多行换行行与其他信息行未改。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-song-info-path-marquee.log`）exit 0（check arkts 471 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 基线；build SUCCESSFUL；encoding 588 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 651/651（`.ai/evidence/unit-song-info-path-marquee.log`）。未做真机 UI 验收（人工验证：歌曲信息面板长文件路径单行跑马灯滚动、无省略号截断，短路径静止；长按复制、无障碍文本与其他信息行正常；如 `textAlign(End)` 下不滚动或起始位置异常需调整对齐/宽度）；尚未 git commit。
- 2026-12-19 播放页收藏按钮与封面右对齐：`pages/PlayerPage.ets` 中 `CoverAndInfo` 的歌曲信息 `Row` 宽度由 `this.embedded ? '100%' : this.coverDimension()` 统一为 `this.coverDimension()`，并移除嵌入式下的左右 padding（原 `left: coverInset()`、`right: Theme.PAGE_PADDING`）及已无引用的 `coverInset()` 方法；`CoverAndInfo` 外层 Column 本就 `alignItems(HorizontalAlign.Center)`，封面 Stack 与信息 Row 同宽居中后左右边界一致，收藏按钮右边缘与封面右边缘对齐、标题/歌手左边缘与封面左边缘对齐；收藏按钮尺寸/图标/材质/按压/弹跳/无障碍/点击与其它布局未改。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-player-favorite-align.log`）exit 0（check arkts 471 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 基线；build SUCCESSFUL；encoding 588 files 0 U+FFFD；invalidation/schema/silent catch/V1-V2 全过）；全量单测 651/651（`.ai/evidence/unit-player-favorite-align.log`）。未做真机 UI 验收（人工验证：竖屏/外屏紧凑/平板横屏分栏播放页收藏按钮右边缘均与封面右边缘对齐，标题/歌手左缘对齐封面左缘、长标题跑马灯与收藏点击/弹跳/材质正常；非嵌入式布局无跳动或宽度回归）；尚未 git commit。
- 2026-12-19 NAS 在线播放 DRAM 单曲缓存（待真机验证）：新增 `service/webdav/OnlineAudioMemoryCache.ets`（动态上限纯函数 `onlineAudioMemoryLimitMb/Bytes`：`clamp(floor(appMemoryMb/3),32,128)`，`isRamConstrainedDevice` 或查询失败/非法回退 64MB；`queryOnlineAudioCacheLimitBytes` 调 `appManager.getAppMemorySize/isRamConstrainedDevice`；`OnlineAudioCacheCore` 256KB 分块 Map、generation 代际校验、`begin/clear/putChunk/getChunk/cachedBytes`、总大小 ≤ 上限才启用）与 `service/webdav/OnlineAudioStreamLoader.ets`（实现 `media.MediaSourceLoader`，`open/read/close` 箭头属性绑定；`preflight` 预取首块校验 HTTP Range；按需拉取分块 + 可取消 HTTP `requestInStream` Range 6/8/15s 超时、`respondHeader` 一次、`respondData` 按 64KB 推送并处理 `>0/-2/-3/0` 背压、EOF `finishLoading SUCCESS`、失败错误码、`dispose` 取消在途请求清句柄）。`AudioService` 新增 `onlineCacheCore/onlineCacheLoader/onlineCacheLimitBytes`，`init` 异步查询上限，`loadOnline` 在 `destroyPlayer` 后 `begin` + `preflight` 成功用 `mediaSource.setMediaResourceLoaderDelegate(loader)` 否则回退现有直连 URL；`destroyPlayer` 开头与公开 `clearOnlineMemoryCache()` 立即 dispose 加载器并清空字节（覆盖本地/在线切歌、stop、release、错误、投播）。`OnlinePlaybackController` 的 `OnlinePlaybackAudio` 新增 `hasPlayer/play/clearMemoryCache`，新增 `repeatCurrent()`（`SINGLE` 下 `nextOnline/previousOnline` 复用当前播放器 `audio.play()` 的 completed→seek(0) 重播且不清缓存；无播放器才激活重载），`activateOnlineSong/playNasOnline/leaveOnlineMode/stopForRemovedConnection` 立即清缓存；`PlayerViewModel` 接线。新增 `OnlineAudioMemoryCache.test.ets` 6 条并更新 `OnlinePlaybackController.test.ets` 2 条（单曲复用不重载、切歌/离开清缓存）并注册 `List.test.ets`。验证：`devecocli check arkts` 8 files 0 errors（loader 新增 INTERNET 权限 warning 为既有权限提示）；`scripts/gate.ps1`（`.ai/evidence/gate-online-audio-dram-cache.log`）exit 0（check arkts 473 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 基线；build SUCCESSFUL；encoding 591 files 0 U+FFFD；invalidation 473 files/schema/silent catch/V1-V2 全过）；全量单测 659/659（原 651 + 缓存 6 + 在线控制 2，全部 Success，`.ai/evidence/unit-online-audio-dram-cache.log`）。未做真机验证（人工重点：NAS 20MB 歌曲单曲循环 5 次首轮约 20MB、后续音频流量不再增长；MP3/FLAC/OGG/M4A 起播/暂停/拖动（缓存内与未缓存）/单曲循环/手动下一首上一首；切本地/切歌/停止/退出/删除连接后缓存释放；超大/未知大小/不支持 Range 服务器回退直连；若 MediaSourceLoader 反压或 EOF 行为异常可将 `ONLINE_AUDIO_DRAM_CACHE_ENABLED=false` 回退）；尚未 git commit。
- 2026-12-19 在线播非 Wi-Fi 流量提示：`common/NetworkState.ets` 新增 `isNonWifiConnected()`（默认网络无连接/无 bearer/异常返回 false；已联网且 bearerTypes 不含 `BEARER_WIFI` 返回 true，蜂窝/以太网等均视为非 Wi-Fi；不改既有 `isWifi()`）。`OnlinePlaybackController` 的 `OnlinePlaybackHost` 新增 `isNonWifiConnected`，`startOnlineTarget` 在流地址与自签名校验通过后调用 `warnMobileDataIfNeeded(song.id)`（非 await 不阻塞播放）：捕获当前 `onlineSessionToken` 与歌曲 id，异步查询为非 Wi-Fi 且会话/歌曲仍匹配时 `host.showToast(I18n.t('online_playback_mobile_data_warning'), TOAST_DEFAULT_MS)`，Promise `.catch` 标记 `silent-ok`；`repeatCurrent` 单曲循环不触发。`viewmodel/hosts/PlaybackHosts.ets` 的 `PlaybackHostContext` 与 `onlinePlayback` 宿主透传 `isNonWifiConnected`，`PlayerViewModel.buildPlaybackHostContext` 接 `NetworkState.isNonWifiConnected()`。base/en_US `string.json` 新增 `online_playback_mobile_data_warning`（中文「在线播放，注意流量消耗」/英文 `Online playback may consume mobile data.`），`Toast提示文案清单.md` 第 2 节加行并更新总数 114→115。`OnlinePlaybackController.test.ets` 的 `OnlineState` 增加 `nonWifi/nonWifiDeferred`、宿主补 `isNonWifiConnected`，新增 3 条用例（非 Wi-Fi 提示、Wi-Fi 不提示、会话切换后陈旧网络回调不提示）。验证：`devecocli check arkts` 5 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-online-playback-data-toast-2.log`；旧 log 首次因文件被占用写入失败）exit 0（check arkts 473 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 基线；build SUCCESSFUL；encoding 591 files 0 U+FFFD；invalidation 473 files/schema/silent catch 89/89/V1-V2 全过）；全量单测 662/662（原 659 + 新增 3，全部 Success，`.ai/evidence/unit-online-playback-data-toast.log`）。未做真机网络切换验证（人工验证：蜂窝网络从 NAS 页起播/在线切歌立即 Toast「在线播放，注意流量消耗」一次；Wi-Fi 播放无提示；单曲循环不重复弹；快速切歌/退出无迟到提示；无网络不弹该提示）；尚未 git commit。
- 2026-12-19 在线单曲循环二次播放缓存诊断日志（仅日志不改行为，待用户手动复现抓日志）：`AudioService.loadOnline` 增加 `loadOnline song/size/startPosition/limitMb/limitBytes`，禁用分支细化为 `disabled reason=switchOff|sizeUnknown|sizeExceedsLimit|inactive`，enabled/preflight fallback 日志补 limitMb/cachedBytes，`play()` completed 分支增加 `replay completed song=`，`clearOnlineMemoryCacheInternal` 日志补 song id；`OnlinePlaybackController` 增加 `activate`、`repeat current hasPlayer`、`repeat fallback activate`、`nextOnline mode/current` 日志；`OnlineAudioStreamLoader` 增加 `preflight start/result elapsedMs`、`fetch start/result`（preflight、chunk 索引、start、length、timeout、ok、HTTP status、timedOut、cancelled、bytes、expected、elapsedMs）、`open/close/finish` 日志及 `OnlineStreamHandle.cacheHitChunks/fetchedChunks` 统计。验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-online-cache-diagnostics.log`）exit 0（check arkts 473 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 基线；build SUCCESSFUL；encoding 591 files 0 U+FFFD；invalidation 473 files/schema/silent catch/V1-V2 全过）；全量单测 662/662（`.ai/evidence/unit-online-cache-diagnostics.log`）。`devecocli build` SUCCESSFUL；已 `devecocli run --skip-build --device 192.168.3.101:35525` 安装并启动到 Mate 80 Pro（Smoke PASS），交由用户手动复现大文件在线单曲循环两遍后抓取 `OnlineCache` 日志判读（重点：是否 `disabled reason=sizeExceedsLimit`、`preflight fallback`、第二遍是否误入 `loadOnline`/`activate`，以及第二遍是否出现 `fetch start/result` 及 chunk 列表）；尚未 git commit。
- 2026-12-19 单曲循环二次播放仍拉 NAS 的定位结果（Mate 80 Pro 自动操作 + 轮询日志 `.ai/evidence/log-online-cache-poll.txt`）：点 NAS 页「播放全部 3」触发起播，日志：`loadOnline song=nas:...Mustang cabriolet - Paris Brune.flac size=161280586 startPosition=0 limitMb=128 limitBytes=134217728` → `disabled reason=sizeExceedsLimit ... size=161280586 limitMb=128 limitBytes=134217728`。结论：该 FLAC 约 153.8MB，超过当前动态缓存上限 128MB（appMemory/3 上限夹到 128MB），按设计禁用 DRAM 缓存并回退直连 URL 流式播放；单曲循环的 `nextOnline mode=1 → repeat current hasPlayer=true → replay completed` 路径正常，但无 loader 缓存，所以 AVPlayer seek(0) 重新向 NAS 拉流，并非 repeatCurrent 或缓存命中逻辑故障。测试后已停止轮询脚本并点击迷你播放器暂停。下一步待与用户确认大文件策略（放大部分分块缓存/提高上限/磁盘缓存/多首 LRU 共享预算）；尚未 git commit。
- 2026-12-19 单曲 DRAM 缓存上限改为系统可用剩余内存的 1/3（用户取消多首缓存需求）：`service/webdav/OnlineAudioMemoryCache.ets` 移除 `appManager.getAppMemorySize/isRamConstrainedDevice` 与 32/64/128MB 夹取逻辑，改用 `hidebug.getSystemMemInfo().availableMem`（KB）计算 `Math.floor(availableMemKb / 3) * 1024` 字节，新增纯函数 `onlineAudioCacheLimitBytesFromAvailableKb` 与同步 `readOnlineAudioCacheLimitBytes()`（异常/非法值回退 64MB，日志 `budget availableMemMb/limitMb/limitBytes`）；`AudioService.init` 与每次 `loadOnline` 刷新上限；单测更新为可用剩余内存 1/3 边界（含无下限/上限夹取、20MB/100MB/1GB、0/-1/NaN 回退 64MB）。验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-cache-available-memory.log`）exit 0（check arkts 473 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 基线；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 662/662（`.ai/evidence/unit-cache-available-memory.log`）；`devecocli build` SUCCESSFUL 并安装启动到 Mate 80 Pro；设备实测日志 `.ai/evidence/log-budget-available-mem.txt`：`budget availableMemMb=5176 limitMb=1725`（冷启动 init）；自动操作 NAS 页播放 154MB FLAC 日志 `.ai/evidence/log-cache-enabled-test.txt`：`budget availableMemMb=5275 limitMb=1758 limitBytes=1843745792`、`loadOnline ... size=161280586 limitMb=1758`、`preflight start` → `fetch result preflight=true chunk=0 ok=true status=206` → `enabled ... cachedBytes=262144`、`open uuid=1` 及后续 chunk 1..n 206 拉取缓存；测试后已点击迷你播放器暂停。未等待整首自然循环完成（缓存已启用，重复路径 `repeat current → replay completed` 此前已实测；完整 154MB 缓存后单曲循环应零 NAS 拉取，待人工再确认）；尚未 git commit。
- 2026-12-19 单曲 DRAM 缓存上限最终口径改为 APP 内存额度 1/3：`OnlineAudioMemoryCache.ets` 移除 `hidebug.getSystemMemInfo`，恢复 `appManager.getAppMemorySize()`（`@kit.AbilityKit`）并新增纯函数 `onlineAudioCacheLimitBytesFromAppQuotaMb(appMemoryMb)`：`<=0/非法` 回退 64MB，否则 `Math.floor(appMemoryMb / 3) * 1024 * 1024` 字节，无 32MB 下限与 128MB 硬上限；`readOnlineAudioCacheLimitBytes()` 改为 async Promise 调 `getAppMemorySize`，日志 `budget appMemoryMb/limitMb/limitBytes`。`AudioService.configureOnlineCacheLimit` 改 async，`init` 异步调用，`loadOnline` 在日志前 `await configureOnlineCacheLimit()` 并校验 token 防切歌竞态。`OnlineAudioMemoryCache.test.ets` 改为 APP 额度用例（240→80MB、512→170MB 无 128 限制、1024→341MB、90→30MB 无 32 下限、96→32MB、300→100MB，0/-1/NaN→64MB）。验证：`devecocli check arkts` 3 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-cache-app-quota.log`）exit 0（check arkts 473 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 基线；build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 662/662（`.ai/evidence/unit-cache-app-quota.log`）；`devecocli build` SUCCESSFUL 并安装启动到 Mate 80 Pro；自动操作 NAS 页播放 154MB FLAC 日志 `.ai/evidence/log-cache-app-quota-test.txt`：`budget appMemoryMb=512 limitMb=170 limitBytes=178257920`、`loadOnline ... size=161280586 limitMb=170`、`preflight ok status=206`、`enabled ... cachedBytes=262144`、`open uuid=1` 及 chunk 1..n 206 拉取缓存；测试后已点击迷你播放器暂停；尚未 git commit。
- 2026-12-19 移除在线 DRAM 缓存机制与调试代码，保留非 Wi-Fi 播放 Toast：删除 `service/webdav/OnlineAudioMemoryCache.ets`、`service/webdav/OnlineAudioStreamLoader.ets`、`test/OnlineAudioMemoryCache.test.ets`，`List.test.ets` 移除注册；`AudioService.ets` 移除缓存 imports/常量/字段、`configureOnlineCacheLimit`、`clearOnlineMemoryCache(_Internal)`、`loadOnline` 预检/loader/`OnlineCache` 日志并恢复直连 `setMediaSource`、`play()` 的 `replay completed` 日志、`destroyPlayer` 清缓存调用及诊断用 `bufferingUpdate` 监听/off；`OnlinePlaybackController.ets` 移除 `OnlinePlaybackAudio` 的 `hasPlayer/play/clearMemoryCache`、`repeatCurrent`、SINGLE 复用分支、`playNasOnline/activateOnlineSong/leaveOnlineMode/stopForRemovedConnection` 的 `clearMemoryCache()` 与 `OnlineCache` 诊断日志/`Logger` import；`PlayerViewModel.ets` `buildOnlinePlaybackAudio` 移除缓存接线；`OnlinePlaybackController.test.ets` 移除缓存字段/2 条缓存用例/stop 用例清缓存断言，保留 `isNonWifiConnected`、`warnMobileDataIfNeeded`、`online_playback_mobile_data_warning` 资源/清单、`PlaybackHosts`/`PlayerViewModel` 非 Wi-Fi 接线及 3 条 Toast 单测。验证：递归 grep 无 `OnlineCache|OnlineAudioMemoryCache|OnlineAudioStreamLoader|onlineCache|repeatCurrent|clearOnlineMemoryCache|bufferingUpdate|replay completed` 残留；`devecocli check arkts` 5 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-remove-online-cache.log`）exit 0（check arkts 471 files 0 errors；lint Errors 0 / 17 warning / 1 suggestion 基线；build SUCCESSFUL；encoding 588 files 0 U+FFFD；invalidation 471 files/schema/silent catch 87/87/V1-V2 全过）；全量单测 654/654（原 662 删除缓存 8 条，`.ai/evidence/unit-remove-online-cache.log`）；`devecocli build` SUCCESSFUL 并安装启动到 Mate 80 Pro；自动操作 NAS 播放 37MB 处 FLAC `ウルトラマンメビウス` 等待 85 秒后播放页 `Slider=90086` / `1:30`（超过原卡死点 1:04），确认直连流式恢复稳定，测试后点击播放页主按钮暂停；尚未 git commit。
- 2026-12-20 修复左右跟手切换曲库标签页时目标页列表要松手后才加载：根因① ArkUI `Tabs` 的 `TabContent` 内容默认首次显示才构建；② `IndexDataSourceSync.syncSources()` 只同步 `state.viewMode` 数据源，而 `viewMode` 仅在松手触发 `onAnimationStart`/`onChange` 时更新，未访问标签数据源为空。实现：`LibraryTabs.ets` 新增 `adjacentTabIndices`/`adjacentIndexForSwipeOffset` 纯函数；`Timing.ets` 新增 `TAB_PREFETCH_SETTLE_MS=120`/`TAB_PREFETCH_DEBOUNCE_MS=400`；`IndexDataSourceSync.ets` 抽出 `syncSourceForMode(mode)` 并改造 `IndexDataSourceSyncHost.isPlaylistDetail(mode)`；`IndexTabsController.ets` 新增 `onTabsAppear/onSourcesChanged/onLibraryTabAnimationEnd/onTabContentLayoutChanged/onTabGestureSwipe`，维护 `tabsReady/preloadedTabModes/pendingPreloadModes/tabPreloadEpoch/preparedSourceModes/swipePreparedIndex/adjacentPrepTimer`，仅对未加载相邻页调用 `TabsController.preloadItems`、先同步相邻数据源再预加载内容，手势首帧兜底一次，动画结束后 120ms/输入变化 400ms 防抖避免动画中重算，`dispose()` 清理；`LibraryPageView.ets` 的 `LibraryTabHost` 增加 `onTabsAppear/onTabGestureSwipe` 并绑定 `Tabs.onAppear/onGestureSwipe`；`IndexAssembly.ets` 的 `syncSources()` 通知 `tabs.onSourcesChanged()`、`buildPageHost` 接新回调与 mode-aware 详情方法、`buildDataSourceSyncHost`/`buildDetailHost` 签名接线；`Index.ets` 的 `onLayoutChanged` 通知 `onTabContentLayoutChanged()`；`IndexViewQueries.ets` 的 `isDetailViewIn/libraryOverlayOpenIn` 歌单分支改按 `mode` 判定；`IndexSearchSortController.sortSongListForUi` 增加 `pageMode` 参数并在 `IndexDetailPresenter`/`IndexAssembly` 透传；新增 `LibraryTabs` 2 条单测并更新 `IndexViewQueries` 旧断言、`DetailPresenterMode` host 签名。未设置 `cachedMaxCount`（保持默认全量缓存保留滚动状态）。验证：`devecocli check arkts` 13 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-tab-preload.log`）exit 0（check arkts 480 files 0 errors；lint Issues 20 / Errors 0 / Warnings 18 / Suggestions 2；CompileArkTS 重新编译完成、build SUCCESSFUL；encoding 600 files 0 U+FFFD；invalidation/schema/silent catch 89/89/V1-V2 全过）；全量单测 668/668（Tests run 668, Failure 0, Error 0, Pass 668，`.ai/evidence/unit-tab-preload.log`，含新增 `library_tabs` 2 条与更新后的 `index_view_queries`/`IndexDetailPresenterMode`）。未做 UI 自动化/真机验收（人工重点：冷启动未访问其他标签直接慢拖，手指未松时目标页列表已随页面显示；快速连续/动画中反向滑动不空白不错位；导入删除/排序/搜索/语言/布局/封面恢复后滑动显示最新内容；歌单或分组二级页打开时滑入直接显示二级列表、NAS 远程排序正确；标签重排/NAS 连接增删/点击切标签/管理搜索禁用滑动/下拉刷新/字母索引/滚动位置无回归）；尚未 git commit。
- 2026-12-20 NAS 错误提示补充连接名称并去掉“服务器”措辞：`WebDavErrorMapping.ets` 新增 `webDavConnectionContextName`（名称优先、空则回退 host）、`webDavHttpStatusLabel`（仅识别 `http NNN`/`move http NNN` 返回 `HTTP NNN`）、`webDavErrorMessage`（`webdav_error_named` 包装基础文案）、`webDavErrorToastMessage`（PROTOCOL 且含 HTTP 状态时追加 `webdav_error_with_detail`）；`WebDavImportCore`/`WebDavImportController` 新增 `errorConnectionName`（`@Trace`），`setError/handleError` 接收连接上下文名、`clearError` 清空、`showErrorToast` 改用组装文案并跳过 CANCELLED；`WebDavBrowseController`（连接/列目录/编辑回填）、`WebDavConnectionController`（保存/测试连接）、`WebDavDownloadController`（下载失败）、`WebDavUploadController`（`showErrorToast` 新增 `errorDetailOf` 与连接名参数，6 处调用补名称）透传上下文；`WebDavUi.webDavErrorText` 增加可选连接名返回 `ResourceStr`，连接列表 `ErrorBanner` 与表单 `ErrorText` 传 `controller.errorConnectionName`；base/en_US 改写 `webdav_protocol_failed`（响应异常/Unexpected response）、`webdav_dns_failed`（无法解析地址/Address could not be resolved）、`webdav_unsupported`（不支持 WebDAV/WebDAV is not supported）并新增 `webdav_error_named`（「%s」%s / %s: %s）、`webdav_error_with_detail`（%s（%s） / %s (%s)）；`WebDavErrorMapping.test.ets` 新增 3 条（toast key 映射、上下文名、HTTP 状态提取）。验证：`devecocli check arkts` 11 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-nas-error-name-2.log`，touch 强制重编译后）exit 0（check arkts 480 files 0 errors；lint Issues 20 / Errors 0 / Warnings 18 / Suggestions 2；CompileResource/CompileArkTS 重新编译完成、build SUCCESSFUL；encoding 600 files 0 U+FFFD；invalidation/schema/silent catch 89/89/V1-V2 全过）；全量单测 671/671（Tests run 671, Failure 0, Error 0, Pass 671，`.ai/evidence/unit-nas-error-name.log`，含新增 3 条 `webdav_error_mapping`）。未做 UI 自动化/人工验收（人工重点：NAS 标签页/导入面板连接、进入目录、下拉刷新、连接测试、上传到 NAS 异常时 Toast/列表或表单错误标题带「连接名」且不出现“服务器”，HTTP 500 等协议错误显示「连接名」响应异常（HTTP 500），名称为空回退主机，取消不弹错，英文显示 `Home NAS: Unexpected response (HTTP 500)`）；尚未 git commit。
- 2026-12-20 NAS 协议说明与扫描局域网文案调整：base/en_US `string.json` 中 `nas_protocol_webdav_desc` 改为「支持浏览、在线播放、下载与上传」/ "Browse, stream, download, and upload files"，`nas_protocol_dlna_desc` 改为「支持浏览、在线播放与下载（只读）」/ "Browse, stream, and download (read-only)"；删除 `nas_discover_hint` 资源及 `WebDavDiscoveryMenu.Header` 内的说明 `Text`（标题列仍保留「局域网设备」）。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-nas-text-update-2.log`，touch 强制重编译后）exit 0（check arkts 480 files 0 errors；lint Issues 20 / Errors 0 / Warnings 18 / Suggestions 2；CompileResource/CompileArkTS 重编译完成、build SUCCESSFUL；encoding/invalidation/schema/silent catch/V1-V2 全过）；全量单测 671/671（`.ai/evidence/unit-nas-text-update.log`）。未做 UI 自动化验收；尚未 git commit。
- 2026-12-20 歌词页列表首尾版权说明（用户确认：随歌词滚动，带歌词来源；仅翻译声明著作权，罗马音不声明）：新增 `common/LyricsCopyright.ets`（`lyricsCopyrightSourceLabel`：api netease/qq/lrclib 用 source_netease/source_qq/source_lrclib，local 用 `lyrics_copyright_source_local`「本地文件」，其余 `lyrics_copyright_source_unknown`「未知来源」；`hasLyricsTranslationContent` 仅检测 `translation` 非空、忽略 `romaji`；`lyricsCopyrightText` 拼接基础行与含翻译时的第二行）；`PlayerViewModel.lyricsCopyrightSourceName()` 读取 `@Trace lyricsSourceSignature` 建立刷新依赖，按 `song.onlineOnly` 取在线/缓存 `LyricsSource`；`LyricsPage` 新增 `@Local lyricHasTranslation`（`refreshLyricLines` 更新）、`CopyrightNotice` Builder（`Theme.F_AUX` 12fp + `Theme.TEXT_3` 淡色居中、`textSidePadding` 左右留白、上下 18vp、行高 18vp），`List` 首尾各加一个版权 `ListItem`，`scrollToIndex(index)` 改为 `index + LYRIC_LIST_HEADER_ITEMS(1)` 避免歌词定位错行；base/en_US `string.json` 新增 `lyrics_copyright_main`（歌词来自%s，版权归原作者所有 / Lyrics from %s. Copyright belongs to the original authors.）、`lyrics_copyright_translation`（翻译著作权归%s所有 / Translation copyright belongs to %s.）、`lyrics_copyright_source_local`、`lyrics_copyright_source_unknown`；新增 `LyricsCopyright.test.ets` 3 条并注册到 `List.test.ets`。验证：`devecocli check arkts` 5 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-lyrics-copyright-2.log`，touch 强制重编译后）exit 0（check arkts 481 files 0 errors；lint Issues 20 / Errors 0 / Warnings 18 / Suggestions 2；CompileResource/CompileArkTS 重编译完成、build SUCCESSFUL；encoding 602 files 0 U+FFFD；invalidation/schema/silent catch 89/89/V1-V2 全过）；全量单测 674/674（Tests run 674, Failure 0, Error 0, Pass 674，`.ai/evidence/unit-lyrics-copyright.log`，含新增 `lyrics_copyright` 3 条）。未做 UI 自动化/人工验收（人工重点：在线歌词/本地歌词/未知来源首尾淡色小字文案与来源名正确；含翻译才追加「翻译著作权归…所有」，仅罗马音或原文+罗马音不追加；滚到最顶/最底可见；点击歌词与自动跟随居中不错行；分栏/紧凑/深浅色/大字体/英文回归）；尚未 git commit。
- 2026-12-20 歌词菜单无翻译/罗马音时隐藏对应开关行：仅改 `pages/index/sheets/SongActionSheet.ets`，翻译/罗马音两行由“不可用时置灰禁用”改为 `if (this.lyricsTranslationAvailable)` / `if (this.lyricsRomajiAvailable)` 条件渲染；行内固定正常色（Icon `TEXT_2`、Text `TEXT_1`），移除 Toggle `.enabled(...)`、行 `.opacity(DISABLED_ACTION_OPACITY)`/`.animation(D_DISABLED)`/`.accessibilityStateDescription(disabled_a11y)` 与 onChange 的 `!available` 守卫，移除不再使用的 `DISABLED_ACTION_OPACITY` 导入，更新字段与 `syncLyricsAnnotationState` 注释；保留开关镜像、来源标签 `（译）/（音）` 后缀、更换歌词/歌词偏移/桌面歌词行及弹层高度策略不变。验证：`devecocli check arkts` 1 file 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-lyrics-menu-hide-2.log`，touch 强制重编译后）exit 0（check arkts 481 files 0 errors；lint Issues 20 / Errors 0 / Warnings 18 / Suggestions 2；CompileArkTS 重编译完成、build SUCCESSFUL；encoding 602 files 0 U+FFFD；invalidation/schema/silent catch 89/89/V1-V2 全过）；全量单测 674/674（`.ai/evidence/unit-lyrics-menu-hide.log`）。未做 UI 自动化/人工验收（人工重点：有译文/罗马音时对应开关行显示且颜色正常可切换；仅译文或仅罗马音时只显示对应行；两者都无/空歌词时两行隐藏仅保留更换歌词/歌词偏移/桌面歌词；菜单打开期间歌词加载完成或切歌/换源/清除后行实时出现或消失、面板高度自然收缩；来源菜单（译）（音）与其它行无回归）；尚未 git commit。
- 2026-12-20 引入 libsmb2 并为 NAS 增加 SMB2/3 支持（浏览/下载导入/上传，在线播放与在线元数据按用户确认暂不做）：原生层在 entry/src/main/cpp/libsmb2 落地 libsmb2 7.0.0 源码（仅保留 lib/include/COPYING/LICENCE/README，裁剪 examples/tests/utils 等）与 LGPL 许可，entry/src/main/cpp/libsmb2_config/config.h 提供 OHOS 配置；entry/src/main/cpp/CMakeLists.txt 编译独立无版本 libsmb2.so 与 NAPI libnightsea_smb.so（smb_bridge.*、smb_napi.cpp、types/libnightsea_smb/index.d.ts 与 oh-package 声明；entry/build-profile.json5 增加 externalNativeOptions arm64-v8a/x86_64，entry/oh-package.json5 增加本地依赖），提供 connect/stat/list/openRead/read/openWrite/write/closeFile/mkdir/rename/unlink/close 的 Promise 接口、连接级串行化、错误码 1..10 映射与 /dev/urandom 随机源，密码仅内存使用不写日志；ArkTS 层 model/WebDavConnection.ets 新增 PROTOCOL_SMB/默认端口 445/SMB 归一化与共享名校验/SMB_UNSUPPORTED，新增 common/SmbRules.ets（共享根解析、路径映射、目录项过滤排序与 MIME、原生错误码映射）与 service/smb/SmbClient.ets（默认导入 libnightsea_smb.so，256KB 分块读写/进度/取消、下载失败删半文件、上传临时文件清理、建目录/改名/删除、关闭）；WebDavClient.ets 增加 SMB 分支并拦截 streamSource，WebDavConnectionRepository/WebDavImportController 对 SMB 在线源返回 undefined，WebDavDedup SMB 稳定键独立协议前缀，WebDavUploadRules 白名单 WebDAV+SMB，WebDavPath 增加 SMB 副标题与 URL 守卫；WebDavImportController 新增 chooseProtocolSmb/startAddSmb/isSmbConnection，NasProtocolChooserView 增加 SMB 卡片，WebDavConnectionFormView 支持 SMB 端口/根路径/预览/校验并隐藏 TLS 选项，base/en_US 新增 SMB 协议/表单/错误/在线播放不支持文案并更新 import_from_webdav_hint；OnlinePlaybackController/PlaybackHosts/PlayerViewModel 增加 isNasSmbConnection 拦截并 Toast，SMB 元数据不发起请求；新增 SmbRules.test.ets（5 条）并在 OnlinePlaybackController.test.ets 增加 SMB 拦截用例、更新 WebDavErrorMapping.test.ets，List.test.ets 注册；docs/webdav-import.md 更新 SMB 范围/矩阵/架构/验证/限制。验证：devecocli check arkts 483 files 0 errors；scripts/gate.ps1（.ai/evidence/gate-smb.log）exit 0（check arkts 483 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；CompileResource/CompileArkTS/BuildNativeWithNinja 重新执行、build SUCCESSFUL；HAP 打包 arm64-v8a 与 x86_64 的 libnightsea_smb.so + libsmb2.so；encoding 605 files 0 U+FFFD；invalidation 483 files/schema 8 tables/silent catch 93/93/V1-V2 全过）；全量单测 680/680（Tests run 680, Failure 0, Error 0, Pass 680，.ai/evidence/unit-smb.log）。未做真机安装运行/真实 SMB 共享联调（人工重点：SMB2/3 连接测试与认证失败提示、共享名写入根路径校验、浏览目录只显示目录与音频且排序正常、下载导入/取消/去重、上传/新建文件夹/重名后缀/取消清理/认证重试、点击或全部播放 SMB 歌曲出现不支持在线播放 Toast 且不发起在线元数据请求、错误 Toast 带连接名且无密码日志、重启/云同步连接保留、libsmb2.so 在真机正常加载；如 libsmb2 服务器要求 SMB3 加密/OpenSSL 需按结果补配置）；尚未 git commit。
- 2026-12-20 为 SMB 增加局域网自动发现（mDNS `_smb._tcp` + 同网段 IPv4 TCP 445 探测）：新增 entry/src/main/ets/service/smb/SmbDiscoveryRules.ets（候选构建/按 host:port 去重合并且 mDNS 名称优先、endpoint、IPv4 解析、/24 封顶子网探测目标、prefill；/24 最多 254 个地址、/24 以下限制本地 /24、排除网络/广播/本机/loopback/link-local）与 SmbDiscoveryService.ets（mdns.createDiscoveryService/resolveLocalService + connection.getDefaultNet/getConnectionProperties 取 IPv4 + socket.constructTCPSocketInstance 并发 24、单次 500ms、总预算 6000ms 的 445 探测，仅 TCP 建连不发送凭据，停止/重扫关闭活动 socket，session/probeRun 丢弃迟到结果，mDNS 失败降级到 445 探测）；DiscoveryOrderRules.ets 增加 SMB 前缀与可选 smbKeys 参数（3 参旧调用兼容）；NasProtocolChooserView.ets 启动/停止/重置 SMB 发现并合并 discoveryOrder；WebDavDiscoveryMenu.ets 增加 SMB 候选混排与 SMB 徽标；WebDavImportController.ets 增加 pendingSmbDiscoveryCandidate/startAddFromSmbCandidate/takePendingSmbDiscoveryCandidate 并在所有旧候选清理入口同步清空；WebDavConnectionFormView.ets 在表单挂载时消费 SMB 候选并回填名称/主机/端口（445 不预填），根路径保持 `/` 等待用户填写共享名；base/en_US string.json 新增 smb_badge；新增 entry/src/test/SmbDiscoveryRules.test.ets（4 条）并注册 List.test.ets，DiscoveryOrderRules.test.ets 增加 SMB 顺序用例；docs/webdav-import.md 更新 SMB 发现架构/手工验证/实现要点/已知限制。验证：devecocli check arkts 485 files 0 errors；scripts/gate.ps1（.ai/evidence/gate-smb-discovery.log）exit 0（lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；CompileResource/BuildNativeWithNinja/CompileArkTS 实际执行、BUILD SUCCESSFUL；encoding 608 files 0 U+FFFD；invalidation 485 files/schema 8 tables/silent catch 99/99/V1-V2 0 violation）；全量单测 685/685（Tests run 685, Failure 0, Error 0, Pass 685，.ai/evidence/unit-smb-discovery.log）。未做真机人工验收（重点：同 Wi-Fi 下 mDNS `_smb._tcp` 设备显示名称、Windows/Samba 主机经 445 探测显示 IP、同一 host:port 不重复、点击候选进入 SMB 表单回填且 445 不预填/根路径仍为 `/`、停止/重新扫描清空且无卡顿、无 IPv4 或 mDNS 失败不崩溃、`/16` 只扫本地 `/24`、扫描期间无凭据发送）；尚未 git commit。
- 2026-12-20 裁剪 SMB 原生库并移除 x86_64 打包、模拟器不加载 libsmb2：entry/build-profile.json5 abiFilters 改为仅 arm64-v8a；新增 entry/src/main/ets/service/smb/SmbNativeLoader.ets（Abi 判断 + loadNativeModule('libnightsea_smb.so') 按需加载缓存，非 arm64 直接抛 WebDavErrorKind.SMB_RUNTIME_UNSUPPORTED，不触发 .so 加载），common/SmbRules.ets 新增 SMB_SUPPORTED_ABI/isSmbAbiSupported；SmbClient.ets 去掉静态 .so 导入，构造不加载原生库，connect/list/download/putFile/moveFile/createDirectory/deleteFile 经 requireNative 按需获取，close 仅在已加载时调用 native.close；model/WebDavConnection.ets 新增 SMB_RUNTIME_UNSUPPORTED=13，WebDavErrorMapping.ets 映射 smb_runtime_unsupported，base/en_US string.json 新增“当前环境不支持 SMB”；NasProtocolChooserView.ets 在 isSmbRuntimeSupported() 为 false 时隐藏 SMB 协议卡片且不启动 SMB 发现；新增 entry/src/main/cpp/libsmb2.map（仅导出 smb_bridge 使用的 25 个 API，local: *），entry/src/main/cpp/CMakeLists.txt 过滤 quic.c/smbdirect.c/krb5-wrapper.c，smb2 与 nightsea_smb 启用 -Os -ffunction-sections -fdata-sections 与 -Wl,--gc-sections -Wl,-s，smb2 加 --version-script=libsmb2.map；未删除 vendored libsmb2 源码。测试：SmbRules.test.ets 增加 arm64/x86_64 ABI 判断用例，WebDavErrorMapping.test.ets 增加 SMB_RUNTIME_UNSUPPORTED 映射断言。验证：devecocli check arkts 486 files 0 errors；scripts/gate.ps1（.ai/evidence/gate-smb-trim.log）exit 0（lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1；CompileResource/BuildNativeWithNinja/CompileArkTS 实际执行、BUILD SUCCESSFUL；encoding 609 files 0 U+FFFD；invalidation 486 files/schema 8 tables/silent catch 99/99/V1-V2 0 violation）；全量单测 686/686（Tests run 686, Failure 0, Error 0, Pass 686，.ai/evidence/unit-smb-trim.log）；产物核对（.ai/evidence/size-smb-before.txt / size-smb-after.txt）：HAP 14,055,209 → 11,703,242 字节，HAP 仅含 libs/arm64-v8a/{libc++_shared.so,libnightsea_smb.so 104,560,libsmb2.so 164,696}，无 libs/x86_64；libsmb2.so llvm-size text 437,496 → 161,254，导出定义符号恰好 25 个（smb2_close/closedir/connect_share/destroy_context/fstat/get_error/get_max_read_size/get_max_write_size/get_nterror/init_context/mkdir/open/opendir/pread/pwrite/readdir/rename/set_password/set_random_provider/set_security_mode/set_timeout/set_user/set_version/stat/unlink），libnightsea_smb.so 的 25 个 smb2_* 未定义符号全部由 libsmb2.so 提供，libsmb2.so NEEDED 仅 libc.so、soname libsmb2.so。未做真机/模拟器人工验收（重点：arm64 真机 SMB 全流程正常、HAP 体积与安装体积下降；如有 x86_64 模拟器验证应用启动不加载 .so、无 SMB 卡片、已有 SMB 连接提示“当前环境不支持 SMB”）；尚未 git commit。
- 2026-12-20 SMB 在线元数据/封面加速与排障代码清理：精简 SmbHttpBridge（移除本机 TCPSocketServer HTTP 桥接、configureLoopbackProxyBypass 代理绕过、socket/connection 依赖与 loader open/ready/finish/close 等诊断 info 日志；保留 token 登记与 MediaSourceLoader；source.url 改为 http://localhost/smb/<token>/<name> 仅作 loader token 载体），SmbHttpRules 仅保留 token 路由/URL/内容类型（删除 HTTP 请求/响应/Range 解析）；新增 service/smb/SmbClientPool.ets（按连接空闲池：每连接最多 2 个空闲、120s TTL、连接字段/密码校验、clearConnection、失败 discard），SmbClient 增加 isClosed()，WebDavStreamSource 增加 readRange 回调；SmbBridgeStream 通过连接池复用已认证 SmbClient 并直连 Range 读取（分块拼接、缓存文件句柄、失败丢弃客户端，loader/range 释放时先关闭句柄再归还连接），保留 AudioService 的 MediaSourceLoader/MediaSource 引用；WebDavOnlineMetadataController 对 SMB 源跳过 AVMetadataExtractor/HttpRangeReader，直接解析 mp3/flac/ogg 标签并保存内嵌封面，RangeReadPolicy 新增 nextTagProbeSize，FLAC/OGG 前缀按 requiredBytes 增量补读（SMB 首探 64KB、HTTP 512KB），所有范围读取统一走 readSourceRange；更新 SmbHttpRules.test 与 RangeReadPolicy.test 并删除排障临时日志/布局证据。验证：devecocli check arkts 改动文件 0 errors；scripts/gate.ps1（.ai/evidence/gate-smb-online-opt.log）exit 0（encoding 613 files 0 U+FFFD、invalidation 489 files 0 violation、schema 8 tables aligned、silent catch 101/101、V1/V2 0 violation、build SUCCESSFUL）；全量单测 689/689（Tests run 689, Failure 0, Error 0, Pass 689，.ai/evidence/unit-smb-online-opt.log）；真机 Mate 80 Pro 验证 SMB FLAC 在线播放 prepared→playing 且进度持续前进、点击下一首 SMB 歌曲（Queen of Chinatown）正常切换、在线元数据/封面写入 artwork=cover 且批量 tag fallback 明显提速，日志无 SmbHttp/在线播放失败与 loopback proxy 日志。已知限制：SMB 在线元数据仅解析 mp3/flac/ogg/oga/opus 标签，其他扩展名不支持；尚未 git commit。
- 2026-12-20 播放列表半模态背景跨设备/方向统一：新增 Theme.QUEUE_SHEET_BG = '#232323'；Immersive.sheet(disabled) 在 disabled 时返回 uiMaterial.Material.empty 显式关闭系统沉浸光感（文档要求用 Material.empty 而非 systemMaterial=undefined），Index 的 bindSheet 仅对 SheetKind.QUEUE 使用固定背景 Theme.QUEUE_SHEET_BG + 空材质，其余弹层仍走 Immersive.sheet()/原回退逻辑；真机同一构建验证 Mate 80 Pro 与 MatePad Pro 打开播放列表半模态背景采样均精确为 RGB(35,35,35)/#232323（原来因设备系统材质档位不同分别为 #202120 与 #313336，且与方向/歌曲/手动光感等级无关）；check/build 通过，单测 689/689（unit-queue-bg.log），gate exit 0（gate-queue-bg.log），证据 queue-fixed-mate80.png / queue-fixed-matepad.png 及 queue-sheet-* 对比截图与日志。
- 2026-12-20 新增 NAS 播放应用接续（WebDAV/SMB/DLNA）：`ContinuationSnapshot` 新增可选字段（onlineOnly/album/remoteConnectionId/remoteProtocol/remoteHost/remotePort/remoteRootPath/remoteUsername/remoteUseTls/remoteUdn）与 `ensureContinuationSnapshotDefaults`（保持 schemaVersion=1 兼容旧快照，EntryAbility 调用）；源端移除 `createContinuationSnapshot` 在线早返回，`ContinuationController.createSnapshot` 用连接端点填充 NAS 快照（空路径/自签名/缺连接拒绝）；新增纯规则 `ContinuationNasRules.ets`（连接 id/端点/DLNA UDN 匹配、目标 Song 构造、进度夹紧）、`NasConnectionProbe.ets`（三协议 connect 预检，AUTH 单独分类）、`ContinuationAuthPromptState.ets`（@ObservedV2 复用 WebDavLoginPrompt）与 `NasContinuationRestorer.ets`（目标端匹配/刷新连接/预检、认证失败弹框保存凭据后重试、缺连接/不可达/自签名 Toast、token 丢弃过期任务）；`WebDavConnectionController/WebDavImportController` 新增 `saveAuthCredential` 与 `probeConnectionAccess`（10s 超时）；`OnlinePlaybackController` 新增 `restoreOnlinePlayback` 且 `startOnlineTarget` 增加 autoPlay 参数（暂停态恢复不自动播放）；`PlaybackHosts/PlayerViewModel` 接线并新增 `@Trace readonly continuationAuthPrompt`，`Index` 渲染续接登录框及返回键收键盘/取消处理；base/en_US 新增 `continue_nas_connection_missing`、`continue_nas_unavailable` 并更新 `Toast提示文案清单.md`（117）；新增 `ContinuationNas.test.ets`（20 条）并扩展 `OnlinePlaybackController.test.ets`（3 条）。验证：`devecocli check arkts` 16 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-nas-continuation.log`）exit 0（check arkts 493 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1 基线；build SUCCESSFUL；encoding 618 files 0 U+FFFD；invalidation 493 / schema 8 tables / silent catch 101/101 / V1-V2 0 violation）；全量单测 712/712（`Tests run: 712, Failure: 0, Error: 0, Pass: 712`，`.ai/evidence/unit-nas-continuation.log`）。未做双设备接续人工验收（重点：WebDAV/SMB/DLNA 在线播放源端接续后目标端同连接/同账号密码自动打开播放页并按进度/暂停态/倍速流式恢复；目标无连接/不可达/文件不存在/自签名 Toast；缺密码或错误密码弹登录框预填用户名/地址，正确密码重试开始播放、错误留框提示、取消关闭不播放；本地/云端接续回归）；尚未 git commit。
- 2026-12-20 NAS 接续恢复补拉取元数据/内嵌封面 + 非 Wi-Fi 流量提示：新增 `ContinuationMetadataController.ets`（纯函数 `buildContinuationMetadataTarget`/`applyContinuationMetadataResult`/`cloneOnlineSong`/`canApplyContinuationMetadata`，复用不改名的 `WebDavOnlineMetadataController` 统一处理 WebDAV/SMB/DLNA；`request` 前 `reset`、`cancel` 清理、回调按 activeSongId 与当前在线歌曲 id 丢弃过期结果；失败仅日志不 Toast）；`PlayerViewModel` 的 `restoreOnlinePlayback` 回调末尾异步 `continuationMetadata.request(song)`（不阻塞起播），回写成功时克隆替换 `onlineSong`（触发 PlayerPage/LyricsPage 刷新）+ `onlinePlayback.notifyOnlineCoverChanged()`（coverVersion 刷新 MiniPlayer/Background/共享封面/队列）+ `audio.refreshMetadata()`（AVSession/卡片）+ 歌词为空时清除 online miss 并重试；`setOnlineSongState` 在退出在线或切歌时 `cancel()`；非 Wi-Fi 提示确认走 `startOnlineTarget → warnMobileDataIfNeeded`（播放/暂停态接续与认证重试均触发、Wi-Fi 不提示），为冷启动 UI 未就绪不丢提示新增 `ContinuationController.queueToast(message, durationMs)` + `pendingToastDuration`（`flushToast` 按原时长、`notifyMissing`/restorer 适配统一走 queueToast），`PlayerViewModel.showToast` 在 `uiContext === undefined` 时改为入队。新增 `ContinuationMetadata.test.ets`（8 条）并注册 `List.test.ets`；`OnlinePlaybackController.test.ets` 新增 3 条接续恢复非 Wi-Fi 提示（播放态/暂停态/Wi-Fi 不提示）。验证：`devecocli check arkts` 6 files 0 errors；`scripts/gate.ps1`（`.ai/evidence/gate-nas-continuation-metadata.log`）exit 0（check arkts 494 files 0 errors；lint Issues 18 / Errors 0 / Warnings 17 / Suggestions 1 基线；build SUCCESSFUL；encoding 620 files 0 U+FFFD；invalidation 494 / schema 8 tables / silent catch 101/101 / V1-V2 0 violation）；全量单测 723/723（`Tests run: 723, Failure: 0, Error: 0, Pass: 723`，`.ai/evidence/unit-nas-continuation-metadata.log`）。未做双设备接续人工验收（重点：WebDAV/SMB/DLNA 接续后起播不阻塞、元数据/内嵌封面到达后播放页/歌词页/迷你播放器/背景/播控中心更新并覆盖快照空项、无标签/不支持格式/不可达保持快照与默认封面、切歌/退出在线/新接续丢弃旧结果、歌词为空时元数据到达后重试；蜂窝非 Wi-Fi 接续含冷启动/认证重试/暂停态提示一次「在线播放，注意流量消耗」，Wi-Fi 不提示）；尚未 git commit。
- 2026-12-20 全代码库命名清理（历史遗留 + 风格统一，保留全部持久化/跨设备/资源 key 值）：新增 `docs/naming-compatibility.md` 登记兼容边界、旧→新映射与后续迁移；Stage 1 NAS/WebDav 子系统改名（`model/NasConnection.ets`、`NasBrowserItem.ets`、`common/NasPath.ets` + `service/nas/WebDavUrl.ets`、`common/NasDedup.ets`；`service/webdav/`→`service/nas/` 下 `NasClient`/`NasConnection*`/`NasSecretStore`/`NasPasswordState`/`NasAuthPromptController`/`NasBrowseController`/`NasImport*`/`NasDownload*`/`NasUpload*`/`NasOnlineMetadataController`/`NasStreamSource`/`NasStreamRules`/`NasErrorMapping`、`NasUploadRetryRules.ets` + `WebDavMoveRetryRules.ets`；`sheets/webdav/`→`sheets/nas/` 的 `NasConnectionManagerView`/`ListView`/`FormView`/`NasConnectionSheet`/`NasLoginPrompt`/`NasDiscoveryMenu`；`SheetKind.NAS_CONNECTIONS`(15)、`onOpenNasConnections`、`nasImportController`/`nasBrowseController` 等）；Stage 2 `OnlinePlayback*`→`NasPlayback*`、`Song.onlineOnly`→`nasOnly`（`ContinuationSnapshot.onlineOnly` 保留）、相关 PlayerViewModel/AudioService/UI props/download 链改名与 `playerOpenSeq`/`cloudPlayRequestId` 语义化；Stage 3 服务/模型/common 改名（`ImportSyncNotificationService`、`SongFileInfoService`/`SongCopyText`、`SongExportService`、`OnlineCoverService`/`OnlineLyricsService`、`service/cache`→`service/storage` 与 `LibraryStorageService`/`LibraryDataAccess`/`LibraryStorageLifecycle`/`LibraryStorageAccess`/`LibraryLoadStatus`、`AudioImporter`、`CloudAudioFileAccess`/`CloudAudioUploadFile`/`AudioFileAccess`、`CloudTableSyncService`/`CloudLyricsSyncService`/`CloudUploadJournalCloudAdapter`、`AudioTagService`/`AudioTagScanTask`、`Id3TagParsing`/`Id3PictureData`、`AvSessionMetadataWriter`、`CoverLoadGuard`/`CoverSelection`、`SongShareExportController`、Widget `MusicTransportCard`/`MusicPlayerCard`、BackupAbility 日志 tag `NightSea`）；Stage 4 Viewmodel/pages/components 一致性（`playlistController`/`libraryMutation`/`lyricsUiSignals`、`recomputeLyricsSourceSignature` 合并、`PlaylistSummary`/`LibraryActionRow`/`AddEntryTile`/`PlaybackSpeedEntryBar`/`LibraryTabOrder`、`PlaylistNameSheet`/`SheetKind.PLAYLIST_NAME`(4) 及 `openPlaylistNameSheet`/`openRenamePlaylistSheet` 等、`UPLOAD_TARGET`(18)/`uploadTarget*`、`invalidateVisibleItemKeys`/`refreshSourcesAndVisibleItems`/`cloudLibraryAvailable*`、`lyricsDataSource`、`MusicFolder*` 文件夹同步域与测试改名、`SettingsCloudController` 移至 `pages/settings`、注释/日志 tag 修正）；Stage 5 tests/docs 同步（测试默认函数与 describe 改为 `nas*`/`musicFolder*`，`docs/webdav-import.md`→`docs/nas-import.md`，`god-object-audit`/`performance-redundancy-audit` 加命名更新说明，`naming-compatibility.md` 补充映射）。保留值核对未变（DB/Preferences/AssetStore `nightsea.webdav.`/`webdav://` 去重键/协议值/资源 key `webdav_*`/`ContinuationSnapshot` 字段/通知 ID/form name）。验证：各阶段 `devecocli check arkts` 0 errors；`scripts/gate.ps1` exit 0（`.ai/evidence/gate-naming-stage1.log`~`gate-naming-stage4.log` / `gate-naming-final.log`：check arkts 496 files 0 errors；lint Issues 23 / Errors 0 / Warnings 20 / Suggestions 3；build SUCCESSFUL；encoding 622 files 0 U+FFFD；invalidation 496 files 0 violation；schema 8 tables aligned；silent catch 101/101；V1-V2 0 violation）；全量单测 723/723（`Tests run: 723, Failure: 0, Error: 0, Pass: 723`，`.ai/evidence/unit-naming-stage3.log`/`stage4.log`/`unit-naming-final.log`）；残留旧名 grep 仅剩白名单（协议专用 `WebDav*`、`webdav://`、资源 key、快照 `onlineOnly`、历史 `.ai` 归档）。未做 UI 自动化/真机人工验收（纯改名不改行为；重点回归 NAS 浏览/播放/接续/上下传与设置/歌单上传目标/Widget 卡片名称不变）；尚未 git commit。
- 2026-12-20 历史命名审计与老版本兼容清单更新（仅文档，未改业务代码）：新建 docs/legacy-naming-audit.md（含 WebDAV 跨协议命名专节、P1 名实不符、P2 遗留 Online/Cache/MusicFolder 字段前缀、P3 模块命名、死代码/别名/re-export、分批改名建议）；重写 老版本兼容代码清单.md（按重构后命名校正路径/行号、修正 blockedstates 误述、删除失效条目、补 runMigrations/playStatsKeyedBySongKey/blockedIds 补齐/首次云歌词回填/cloudOrphanCleanupDoneV1/NAS 归一化/歌曲指纹 I 类与测试覆盖）；脚本校验两份文档 362 条 file:line 引用全部存在且行号在范围内。尚未 git commit。
- 2026-12-20 docs/legacy-naming-audit.md 末尾追加 §7 分阶段修改计划（按风险与工作量）：阶段总览、P0–P7、Track B（B1 低风险 / B2 旧格式读取 / B3 高风险迁移）、Track C 加固、建议执行顺序、每批 checklist、验证矩阵与回滚；仅文档改动，未改业务代码/资源；未提交。
- 2026-12-20 用户删除 老版本兼容代码清单.md：清理 docs/legacy-naming-audit.md 与 docs/performance-redundancy-audit.md 中指向该文件的链接/章节引用（改为内联前置条件与说明），未改其它内容；尚未 git commit。
- 2026-12-20 P1/P2 低风险命名清理基线（HEAD db72d41，工作区干净）：`scripts/gate.ps1` exit 0（`.ai/evidence/gate-baseline-p1p2.log`）；全量单测 723/723（Tests run 723, Failure 0, Error 0, Pass 723，`.ai/evidence/unit-baseline-p1p2.log`）。
- 2026-12-20 P1 R0 清理（docs/legacy-naming-audit.md §5.1/§5.2/§5.4/§5.3 部分/§3.4 日志 tag）：删除死导出 dlnaControlUrlValid/isSmbConnectionFor/isSmbProtocol；删除仅测试符号 resolveWebDavPort/parseQqLyricText|Translation|Romaji/stripLyricsTranslation|Romaji/lyricLineWithTranslation/lyricsOffsetOf 并同步 NasPath/ApiParse/LyricsParse/LyricsRules 单测改走 resolveConnectionPort/parseQqLyricBundle/stripLyricsAuxSections/lyricLineWithAux；移除 LyricsSource/SchemaSql 常量/NasImport*/CloudLibraryHost/LyricsHost 兼容 re-export 并迁移导入方；删除 LibraryStorageService.newUuid/isUuid/newSongId 与 CloudMemberCoverStore/CloudTableApi.uploadPlaylistMembersNow（PlaylistController 改调 applyPlaylistMembers，调用方改 IdUtil）；NightSeaPickerRow→PlaylistPickerRow、NightSeaSongGroupSortEntry→SongGroupSortEntry；日志 tag Cache→Storage、SongInfo→SongFileInfo。验证：devecocli check arkts 0 errors；devecocli check lint --incremental Errors 0；scripts/gate.ps1 exit 0（.ai/evidence/gate-p1.log）；全量单测 723/723（Tests run 723, Failure 0, Error 0, Pass 723，.ai/evidence/unit-p1.log）；旧符号 grep 0 残留。尚未 git commit。
- 2026-12-20 P2-A 内部/私有方法与 host 回调键改名（docs/legacy-naming-audit.md §7.4 第 1 项）：NightSeaDatabase.adoptLegacySchema→runV1BaselineMigrations、migrateLegacySongsTable→archiveLegacySongsTable、rebuildSongCoversIfNeeded 拆出私有 dropLegacyCoversTable；MusicFolderRegistry.loadMusicFolderUris→loadAndMigrateMusicFolderUris；CloudSyncConfigStore.load→loadAndReconcileCache；PlayStatsController.load→loadAndMigrate；CloudUploadJournal.recoverPendingUploads→cleanupAbandonedUploads、reconcileOrphanArtifacts→deleteOrphanCloudArtifactsOnce（CloudAudioController 包装/注释/CloudLibraryController/CloudUploadJournal.test 同步）；CloudCoverController.buildCoverRows→prepareCoverRowsAndFiles；CloudTableSyncService.repairStaleDeleteLogs→deleteStaleDeleteLogRows、handleProgress→onSyncProgress（CloudFileSyncService 同名方法未动）；CloudContinuationLoader.ensureContinuationSongEntry→getOrInsertContinuationSongEntry（CloudLibraryController 透传/ContinuationController 同步）；PlayerViewModel 私有 loadLibraryState→initializeLibraryState、downloadCloudOnlySong→downloadCloudSongAndPlay、syncCoverAfterForeground→detectBackgroundCoverChanges、selectHighlightedSongIfNeeded→selectFirstVisibleSongIfNeeded（host 接口/构建/调用同步）、handleCloudSyncDisabled→clearCurrentCloudOnlySongOnSyncDisabled（SettingsCloudController 3 处同步）。验证：devecocli check arkts 0 errors；lint Errors 0；scripts/gate.ps1 exit 0（.ai/evidence/gate-p2a.log）；全量单测 723/723（.ai/evidence/unit-p2a.log）。尚未 git commit。
- 2026-12-20 P2-B 运行期状态与 cache 变量改名（docs/legacy-naming-audit.md §7.4 第 2 项）：PlayerViewModel 的 NightSeaPlayerRuntimeState→PlayerRuntimeState、PLAYER_CACHE_STATE→PLAYER_RUNTIME_STATE、accountCacheValid→accountStateValid（cachedAccountLoggedIn 保留），字段 cache: LibraryStorageService→storage 及全部 this.cache 引用（保留局部 NasPlaybackCoverCache 变量）；SongLibraryStore 字段/构造参数 cache→songStore（CloudContinuationLoader/CloudLibraryReconciler/TrackNumberController/SongShareExportController）；PlaylistStore cache→playlistStore（CloudPlaylistMerger）；SettingsAccess 字段/参数 cache→settings（MusicFolderAutoSyncScheduler/MusicFolderRegistry/PlaybackPreferencesController/LibrarySortStorage/LibraryTabStorage）。保留 Lyrics* 的真实 cache: LyricsCacheAccess、NasPlaybackController.cache、SongFileInfoService 缓存与清单外的 SongInfoPresenter 局部 cache（记入文档偏差）。验证：devecocli check arkts 0 errors；lint Errors 0；scripts/gate.ps1 exit 0（.ai/evidence/gate-p2b.log）；全量单测 723/723（.ai/evidence/unit-p2b.log）；PlayerViewModel 旧状态名/this.cache 残留 0。尚未 git commit。
- 2026-12-20 低风险 P1/P2 清理完成并更新文档：commit 135185d（P1）、f63bb3a（P2-A）、4f50095（P2-B）；docs/legacy-naming-audit.md 更新 §2/§3.3/§3.4/§5.1–§5.4 完成状态、§7.3/§7.4 状态并新增 §7.16 执行记录（偏差：CloudTableApi.uploadPlaylistMembersNow 一并删除、SongInfoPresenter 局部 cache 保留、CloudFileSyncService.handleProgress 未改、LibraryStorageService.isUuid 陈旧注释随包装移除）；各批 scripts/gate.ps1 exit 0、全量单测 723/723。
- 2026-12-20 恢复 SMB x86_64 原生构建并修复模拟器安装失败（9568347）：entry/build-profile.json5 abiFilters 恢复 arm64-v8a + x86_64；common/SmbRules.ets ABI 白名单改为 SMB_SUPPORTED_ABIS=['arm64-v8a','x86_64'] 并更新 isSmbAbiSupported 与注释；service/smb/SmbNativeLoader.ets 更新支持环境注释；test/SmbRules.test.ets ABI 用例改为 supports_smb_on_arm64_and_x86_64_abi（x86_64 为 true，arm64/armeabi-v7a 仍 false）；docs/nas-import.md 更新支持矩阵/架构/手工验收第 30–31 项/ABI 约定/体积基线/已知限制。验证：devecocli check arkts 0 errors；devecocli check lint --incremental Errors 0（仅既有 module.json5 suggestion）；devecocli build BUILD SUCCESSFUL；全量单测 723/723（.ai/evidence/unit-smb-x86_64.log，Failure 0/Error 0）；HAP 核对 entry-default-signed.hap 13,454,221 字节，含 libs/arm64-v8a 与 libs/x86_64 两套 libnightsea_smb.so/libsmb2.so/libc++_shared.so；x86_64 模拟器（Pura X 127.0.0.1:5555）devecocli run --skip-build 安装成功（不再报 9568347）并启动，Smoke PASS，错误日志无 SMB/native 加载失败。待人工验收：模拟器协议选择页 SMB 卡片可见、SMB 连接/浏览/播放正常；arm64 真机回归。
- 2026-12-20 将 APP 版本平滑升级与发布计划写入 docs/legacy-naming-audit.md 新增 §8（8.1 结论分类/8.2 R3 边界与升级前提/8.3 当前 R1 P1/P2 发布与升级步骤/8.4 R2–R4、Track C、Track B 顺序/8.5 验收清单/8.6 测试机升级验证/8.7 风险/8.8 关联文档）；docs/naming-compatibility.md 已被用户删除（用不到了），不新增交叉引用，§8 改为内联 R3 边界；仅文档改动，未改代码/配置/版本号，未构建/单测；工作区另有用户未提交的 SMB x86_64 改动，未触碰；尚未 git commit。
- 2026-12-20 P3 WebDAV 跨协议命名完成（commit 676b5f2）：跨协议符号/注释、WebDAV 专用 props/回调、端口 helper（DEFAULT_REMOTE_HTTP_PORT/DEFAULT_REMOTE_HTTPS_PORT/defaultRemotePort）与测试拆分（NasUploadRetryRules.test.ets 注册）；验证 check arkts 0 errors、full lint Errors 0、scripts/gate.ps1 exit 0（gate-p3.log）、全量单测 723/723（unit-p3.log）。
- 2026-12-20 P4b cloud sync 公开 API 改名（commit 3ce340a）：loadAndApplyCachedState、recordCloudSyncIntent、startOrStopCloudSync、migratePlaylistsSchema、registerPlaylistAndSongMetaTables、register*Table、saveDetached/clearDetached、syncCloudAudioAndReconcile、syncAndReloadCloudAudioManagement、syncAndReloadPlaylistsNow；验证 check arkts 0 errors、lint Errors 0、gate exit 0（gate-p4b.log）、723/723（unit-p4b.log）。
- 2026-12-20 P4c 控制器公开方法/参数语义化（commit a266dc4）：Playlist/Blocklist/CloudCover 等控制器改名与同步；验证 check arkts 0 errors、lint Errors 0、gate exit 0（gate-p4c.log）、723/723（unit-p4c.log）。
- 2026-12-20 P4d PlayerViewModel/services/pages 改名（commit 33b5a92）：resetAndRebuildCaches、requestNotificationPermission*、rebindUiAndAudioCallbacks、nextTrack/previousOrRestart（previousTrack 保留）、publishPlaybackStateToWidgets、applyDefaultCoverAndPush、onCloudBadgeChanged、closeSettingsAndRefreshLibrary、resetSheetUiState、host nextTrack 键、SongActionController、SettingsCloudController.setCloudSyncEnabled、AudioService.stop 保持门面并抽私有 unloadAndReleasePlayer 等；验证 check arkts 0 errors、lint Errors 0、gate exit 0（gate-p4d.log）、723/723（unit-p4d.log）。
- 2026-12-20 P4e NAS 控制器字段改名（commit 6603602）：nasLibraryController/nasTabController/onNasBrowseViewChanged；验证 check arkts 0 errors、lint Errors 0、gate exit 0（gate-p4e.log）、723/723（unit-p4e.log）。
- 2026-12-20 P5a Online→NAS 词根统一（commit c82b829）：buildNasPlaybackCache/Audio、playNasQueue/playNasAll、wasNasPlayback/nasQueueIndex/nasQueueSongs、NAS_LYRICS_CAPACITY、nasLyricsContent、NasStreamMetadataController.ets（原 NasOnlineMetadataController.ets）等；验证 check arkts 0 errors、lint Errors 0、gate exit 0（gate-p5a.log）、723/723（unit-p5a.log）。
- 2026-12-20 P5b MusicFolder 字段/host 键统一（commit d84eb79）：PlayerViewModel/hosts/UI 的 folderSync*/folderAutoSync* 改 musicFolderSync*/musicFolderAutoSync*、musicFolderSyncController/musicFolderRegistry 等，持久化 key 未变；验证 check arkts 0 errors、lint Errors 0、gate exit 0（gate-p5b.log）、723/723（unit-p5b.log）。
- 2026-12-20 P5c setter/过滤/云音频命名对齐（commit 38c7799）：setAudioWifiOnlyEnabled、setAutoUploadImportedEnabled、unblockedSongsForIds、filterUnblockedSongs、cloudLibraryDownloadDir/legacyCloudAudioCacheDir/cloudUploadStagingDir（物理目录未变）；验证 check arkts 0 errors、lint Errors 0、gate exit 0（gate-p5c.log）、723/723（unit-p5c.log）。
- 2026-12-20 P5d Blocklist 术语统一（commit 07b65d7）：BlocklistState/BlocklistRepository/BlocklistSongsStore、blocklistIds/blocklistSongs/isBlocklisted/applyBlocklistStatesToNewSongs/didBlocklistStatesLoadFail、UI/测试/诊断文案与字段；严格保留 R3 字符串 'blockedStates'/'blockedIds'、blockedstates/blocked_states/blocked_ids、blocked 列/属性与 blocked_* 资源 key；验证 check arkts 0 errors、full lint Errors 0（lint-p5d.log）、gate exit 0（gate-p5d.log）、723/723（unit-p5d.log）。
- 2026-12-20 P6a 文件/类/struct 改名（commit df3c1b7）：NasImportCore→NasImportSession、SafeTask→BackgroundFailure、MatchScoring→LyricsMatchScoring、MissingSongs→MissingSongPolicy、SongCollections→SongFiltering；Timing 拆为 CloudSyncTiming/UiTiming/TabTiming/FolderSyncTiming/SearchTiming/NetworkTiming/PlaybackTiming；ContentFingerprint 类迁入 common/ContentFingerprint.ets；formCardHash 拆至 FormCardHash.ets；DisplaySize 常量改 PLAYER_COMPACT_HEIGHT_VP/SCREEN_COMPACT_HEIGHT_VP；MusicFolderRegistry→MusicFolderListController（含 Host）、CloudBadgeSnapshot→CloudBadgeController、SettingsPageController→SettingsPanelController、SortSheet→SongSortSheet、LibraryHeader→LibraryHeaderBar、LyricsOnlineSearch.saveService→saveAsLyricsService；测试文件同步改名；验证 check arkts 0 errors（arkts-p6a.log）、full lint Errors 0（lint-p6a.log）、gate exit 0（gate-p6a.log）、723/723（unit-p6a.log）。
- 2026-12-20 P6b 指纹核心与路径包装去重（commit d0aca93）：FingerprintSampling 新增 fingerprintFromBlocks 供 TaskPool 与主线程 fallback 共用（采样/块大小/SHA-256/v1:<size>:<digest> 不变）；移除 NasPath.normalizeRemotePath/guessAudioExtension 与 SongFileInfoService.fileName/extension 纯转发包装，调用方直调 RemotePath/AudioFormats/FolderPath；按计划保留 MusicFolderService 领域语义包装；新增纯函数指纹测试（总单测 723→724）；验证 check arkts 0 errors（arkts-p6b.log）、full lint Errors 0（lint-p6b.log）、gate exit 0（gate-p6b.log）、724/724（unit-p6b.log）。
- 2026-12-20 P6c Widget 改名（commit d34557f）：MusicCard.ets→MusicSquareCard.ets、struct MusicCard→MusicSquareCard、form_config.json src 更新且 form name/卡片实例契约保持不变；验证 check arkts 0 errors（arkts-p6c.log）、full lint Errors 0（lint-p6c.log）、gate exit 0（gate-p6c.log）、724/724（unit-p6c.log）；桌面卡片人工冒烟待用户执行。
- 2026-12-20 文档收尾：docs/legacy-naming-audit.md 新增 §7.17 P3–P6 执行记录并更新各节状态；.ai/state.md 追加 P3–P6c 记录；最终旧符号 grep 仅剩 R3 字符串 'blockedStates'/'blockedIds'，R3 字面量计数对比基线 db72d41 未变，form_config.json 仅 src 一行变更；工作区保留用户未提交的 SMB x86_64/docs §8 改动，文档改动暂未提交。
- 2026-12-20 P7 i18n 资源键迁移完成（commit 663d6ee；按用户确认 P7a+P7b 同版本合并执行）：base/en_US 两份 string.json 将 65 个旧 key 迁移为 nas_*（60 个跨协议 webdav_*→nas_*、online_playback_*→nas_playback_*、nas_online_a11y→nas_playback_a11y、import_from_webdav/import_from_webdav_hint→import_from_nas/import_from_nas_hint），webdav_unsupported→nas_unsupported 文案改为“不支持该操作 / This operation is not supported”，保留 14 个 WebDAV 专用 webdav_* key（badge/http/allow_self_signed/self_signed_*/http_insecure/dns_failed/tls_failed/cleartext_blocked/not_found/timeout/protocol_failed）；webdav_downloading 为无引用旧 key 且与既有 nas_downloading 冲突，直接删除旧条目；同步 23 业务 + 3 测试 ArkTS 文件与 Toast提示文案清单.md（含 nas_playback_mobile_data_warning 与 NasPlaybackController.ets › startNasTarget 代码位置）；未保留旧 key 一版（用户显式选择同版本删旧 key，回退需 revert 本 commit/安装包）；验证 check arkts 26 files 0 errors（arkts-p7.log）、full lint Issues 29/Errors 0（lint-p7.log）、scripts/gate.ps1 exit 0（gate-p7-final.log，含 build/encoding/invalidation/schema/silent catch/V1-V2）、全量单测 724/724（unit-p7.log，Failure 0/Error 0）；旧 key grep 代码/测试/Toast 0，base 626/en 625 keys；docs/legacy-naming-audit.md 新增 §7.18 并更新 §7.9/§8.4 状态；文档与 state 改动因包含用户已有未提交 §8/SMB 内容暂未提交。
- 2026-12-20 文档新增 §9 R3 数据兼容迁移方案（草案，仅文档改动，未改代码/数据）：列明 R3 原则与不变量、逐类清单/目标/策略（本地 RDB blocked_states/blocked_ids、blocked 字段保留、Preferences blockedStates/blockedIds、folderUris/autoSyncFolderKeys、云表 blockedstates、nasconnections 旧列、webdav:// 前缀、nightsea.webdav. 别名、webdav/webdav-tab 临时目录、cloud_library/cloud_audio、ContinuationSnapshot.onlineOnly、Widget form name/form-card 文件、保留的 WebDAV 专用资源 key）、R3-P0~P5 执行阶段、验证/故障注入/回滚边界与待确认决策；更新 §8.8 关联文档；文档改动与既有未提交 §8/SMB 文档保持未提交。
- 2026-12-20 文档收窄 R3 迁移范围为方案 B（仅文档改动，未改代码/资源/数据）：用户确认云端与跨设备数据全部冻结不改，本轮仅保留纯本地迁移；docs/legacy-naming-audit.md §9 开头增加范围更新说明，§9.5/§9.6 更新决策与建议，新增 §9.7 方案 B（冻结 8 张云表及字段/墓碑/协议值、云端 audio/covers/cloud:///cloudPath、cloud_library/cloud_audio、ContinuationSnapshot 与 Want 键/onlineOnly、webdav:// 前缀、云同步本地控制键、Widget form name/form-card/保留 WebDAV 资源 key；允许范围 R3-L0 准备、R3-L1 本地 blocked_states/blocked_ids→blocklist_* schema 9→10 与 Preferences blockedStates/blockedIds→blocklistStates/blocklistIds、R3-L2 可选临时目录/AssetStore 本机别名/文件夹键、R3-L3 本地 Track B 清理；强调云同步层仍用 blockedstates/blocked 字面量与映射回归测试、schema 回滚需还原 nightsea.db 备份）；文档与 state 改动因包含用户已有未提交 §8/SMB 内容暂未提交。
- 2026-12-20 文档澄清方案 B 本地迁移不回写旧格式（仅文档改动）：docs/legacy-naming-audit.md §9.3/§9.7 明确本地单设备不存在旧客户端并发读写，迁移为旧结构→新结构单向复制一次；新版本只写新表/新键/新别名，不向旧表/旧键/旧别名回写或镜像；旧表/旧键/旧别名保留一版仅作只读迁移源与迁移失败回退；回滚旧安装包需同时还原 nightsea.db 与 Preferences/AssetStore 备份；未改代码/资源/数据，文档改动暂未提交。
