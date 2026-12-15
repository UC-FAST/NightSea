# NightSea 会话状态

## 当前任务

设置页「音量自动增益控制」改为单行四列分段控件：`关闭 / 弱 / 标准 / 强`（已完成，待人工验收）。
上一任务：「智感握姿」三档分段控件已完成。

## 已完成

- `entry/src/main/ets/common/GripMode.ets`（新增）
  - `GripMode`：`AUTO / LEFT / RIGHT`。
  - `gripIndexFromMode()` / `gripModeFromIndex()`：支持自动时 3 项，不支持自动时 2 项（左手/右手），并处理越界下标。
- `entry/src/main/ets/viewmodel/GripState.ets`
  - 删除 `enabled` / `setEnabled()` / `gripEnabled` 读取，新增 `@Trace mode` 与 `gripMode` 持久化。
  - `AUTO` 才订阅 `motion`；`LEFT/RIGHT` 设置固定 `holdingSide` 并 `stop()` 自动订阅。
  - `applyStatus()` 增加 `mode !== AUTO` 守卫，防止迟到传感器回调覆盖固定侧。
  - `holdingSide` 仍是索引侧唯一真值，现有 `@Monitor('grip.holdingSide')` 消费方无需改动。
- `entry/src/main/ets/pages/settings/SettingsSections.ets`
  - `GripSection` 改用官方 `TabSegmentButtonV2` + `SegmentButtonV2Items`。
  - 支持传感器时 3 项（自动/左手/右手），不支持时 2 项（左手/右手）。
  - 卡片布局改为「图标+标题行」+「通栏分段控件」。
- `entry/src/main/ets/pages/SettingsPage.ets`
  - 移除两处 `if (gripState.supported)` 门控，设置项对所有设备可见；`ensureSupport()` 保留用于判定是否显示「自动」。
- `entry/src/main/resources/base/element/string.json` 与 `en_US/element/string.json`
  - 新增 `grip_mode_auto` / `grip_mode_left` / `grip_mode_right`。
- `entry/src/test/GripMode.test.ets`（新增）并在 `entry/src/test/List.test.ets` 注册。
- `docs/song-layout-metrics.md`
  - 默认状态由“智感握姿关闭”改为“默认自动，未检测到左手或设备不支持时索引在右”。

## 验证结果

- `devecocli check arkts`：当前安装的 CLI 不支持该子命令（`unknown command 'arkts'`），改用 lint/build。
- `devecocli check lint --incremental`：0 error；警告均为既有或性能提示，其中 `SettingsSections.ets` 的自定义组件提示为原结构就有。
- `devecocli build`：BUILD SUCCESSFUL。
- `node scripts/check-v1-v2.mjs --check`：0 violation。
- `node scripts/check-invalidation.mjs`：0 violation。
- `node scripts/check-silent-catch.mjs --check`：0 unmarked。
- 本地单测：
  `hvigorw --mode module -p module=entry@default -p product=default -p buildMode=debug test`
  - `UnitTestArkTS` 编译通过。
  - 单独运行 `GripMode` 套件（临时缩减 List.test 后恢复）：BUILD SUCCESSFUL，3 个用例全部通过。
  - 全量套件仅有既有 `entry/src/test/FolderSyncGuard.test.ets:18` 的 `keeps_partial_scan_below_ratio` 断言失败，与本次改动无关。
- `DEVECO_SDK_HOME` 需设为 `C:\Program Files\Huawei\DevEco Studio\sdk` 才能直接运行 hvigorw。

## 待人工验证（UI）

1. 支持传感器的设备：设置 →「交互 → 智感握姿」，显示「自动 / 左手 / 右手」，默认「自动」。
2. 点「左手」→ 字母索引在左；点「右手」→ 索引在右；切回「自动」后左右手握持自动切换索引侧。
3. 固定左手/右手后，握持另一只手不应再自动切边。
4. 不支持握姿传感器的设备/模拟器：只显示「左手 / 右手」，默认「右手」，切换有效。
5. 重启 App：档位保持；固定档重启后仍固定；自动档恢复上次自动检测侧。
6. 视觉：卡片左右留白 16vp，分段控件撑满卡片宽度，三项文字不截断；深色主题下轨道/选中块可辨识。

## 注意

- 默认档为「自动」；若产品要求默认右手，改 `GripState.mode` 初始值与 `loadMode()` 默认值为 `GripMode.RIGHT`。
- 不做旧版 `gripEnabled` 迁移；旧键未删除，但新代码不再读取。用户会重新安装。
- 未修改权限、schema、`module.json5`；`ohos.permission.DETECT_GESTURE` 已存在。
- `TabSegmentButtonV2` 为 API 18+ 官方组件，项目 API 26 可用；默认使用系统深色资源，若视觉验收要求更贴近截图可再覆盖颜色参数。

## 最新任务：音量自动增益四列分段控件

- `entry/src/main/ets/pages/settings/SettingsSections.ets` 的 `PlaybackSection`
  - 新增稳定字段 `loudnessItems`（关闭/弱/标准/强）和 `loudnessIndex()`。
  - 删除旧下拉菜单行（当前值文本、chevron-down、`bindMenu`）与 `loudnessModeValue()`。
  - 改为「图标+标题行」+「通栏 `TabSegmentButtonV2` 四列」，保留在现有「播放」卡片底部。
- 复用现有 `loudnessModeIndex()` / `setVolumeBalanceMode()`，无状态、偏好键、schema、权限变更。
- 「智感握姿」与「音量自动增益」两处 `TabSegmentButtonV2` 均开启 `enableStateAnimation: true`（API 24+），切换选项时选中胶囊有过渡动画。
- 验证：`devecocli check lint --incremental` 0 error；`devecocli build` BUILD SUCCESSFUL；V1/V2、失效层、静默 catch 门禁均 0 violation；单独运行 `AudioLoudness` 套件 BUILD SUCCESSFUL。
- 待人工验收：四列显示与切换、关闭/重启后档位保持、窄屏与横屏双栏文字不截断、标题行不再弹出菜单。

## 最新修复：文件夹首次导入不出现迷你播放器

- 根因：`MusicFolderSyncController.syncOneMusicFolder()` 在扫描循环里调用 `publishImportedSong()`，新歌已增量写入 `songs`；提交阶段仍用 `songsNow.length === 0` 判断首次导入，导致 `wasEmpty` 永远为 false，`selectHighlightedSongIfNeeded()` 不执行。
- 修复：`entry/src/main/ets/viewmodel/controllers/MusicFolderSyncController.ets` 第 757 行改用扫描前快照 `songsAtStart.length === 0`，并加注释说明原因。
- 覆盖入口：选择文件夹后立即同步、手动同步全部文件夹、单文件夹同步都走 `syncOneMusicFolder()`，同一修复生效。
- 验证：`devecocli check lint --incremental` 0 error；`devecocli build` BUILD SUCCESSFUL；V1/V2、失效层、静默 catch 门禁均 0 violation。
- 待人工验收：全新安装/清数据后文件夹导入应选中首行并出现迷你播放器；文件导入回归；已有当前歌曲的同步不重置当前歌曲；多文件夹只由第一个有歌的文件夹完成首次选中；空文件夹不出现迷你播放器。

## 未提交改动：LRC 打开方式与指定歌曲歌词应用（待人工验收）

- 已实现：`resources/rawfile/utd.json5` 自定义 `.lrc` UTD；`module.json5` 新增 file/content 的 FileOpen 技能；`EntryAbility` 分流 LRC；`PlayerViewModel` 外部 LRC 请求状态；`SheetKind.LYRICS_APPLY` + `LyricsApplySheet` 歌曲选择面板；`LyricsController.applyLyricsFromUri()` 复用本地歌词落盘/云同步。
- 验证：lint 0 error；build SUCCESSFUL；`LrcImport` 单测通过；V1/V2、失效层、静默 catch 门禁 0 violation。
- 待人工验收：文件管理器长按 `.lrc` → 打开方式 → 夜海音乐 → 搜索并选择歌曲 → Toast/歌词页生效；冷启动/热启动；音频打开方式回归；`.txt` 不应出现在打开方式。

## 最新任务：应用接续携带倍速（已完成，待人工验收）

- `ContinuationSnapshot`：新增 `playbackSpeed`（默认 1.0x）与 `normalizeContinuationPlaybackSpeed()`；`CONTINUE_SCHEMA_VERSION` 保持 1，兼容旧目标端。
- `ContinuationController`：源端 `createSnapshot()` 写入 `host.getPlaybackSpeed()`；目标端 `restoreAt()` 归一化后传给 `restorePlayback`，日志含 speed。
- `ContinuationHost` / `PlayerHostContext` / `PlayerHosts` / `PlayerViewModel`：新增 `getPlaybackSpeed`，`restorePlayback` 增加 `speed` 入参。
- `PlayerViewModel.applyContinuationPlaybackSpeed()`：更新 `@Trace playbackSpeed`、写入 `playbackSpeed` Preferences、调用 `AudioService.setSpeed()`；在 `audio.load()` 之前执行。
- `EntryAbility`：旧快照缺少/非法 `playbackSpeed` 回落 1.0x；`onContinue` / `handleContinueWant` 日志带 speed。
- 新增 `entry/src/test/ContinuationSnapshot.test.ets` 并注册。
- 验证：lint 0 error；build SUCCESSFUL；新单测通过（既存 `FolderSyncGuard.test.ets:18` 失败除外）；V1/V2、失效层、静默 catch 门禁 0 violation。
- 待人工验收：手机设置 1.5x/0.75x 接续到平板，面板与实际播放一致；暂停态接续；接续后切歌/重启保持；旧源端无该字段按 1.0x 且不拒绝。

## 最新修复：平板端补全播放倍速入口（已完成，待人工验收）

- 根因：平板横屏/展开态走 `PlayerStageView` 的 `PlayerDock embedded:true` 分支，该分支只渲染 `DockBody`；倍速按钮只写在普通竖屏分支。
- `PlayerDock.ets`：导出 `PLAYER_DOCK_EMBEDDED_HEIGHT = PLAYER_DOCK_HEIGHT + SPEED_ENTRY_HEIGHT`；embedded 分支在进度条上方增加 `PlaybackSpeedButton`，保持进度条/播放控件底部对齐。
- `PlayerStageView.ets`：新增 `onOpenSpeed`，透传给嵌入 Dock，嵌入 Dock 高度改用 `PLAYER_DOCK_EMBEDDED_HEIGHT`。
- `Index.ets`：`PlayerStageView` 的 `onOpenSpeed` 打开 `SheetKind.SPEED`。
- `PlayerPage.ets`：embedded 封面可用高度改用 `PLAYER_DOCK_EMBEDDED_HEIGHT`，控件层增高后优先收缩封面。
- 验证：lint 0 error；build SUCCESSFUL；V1/V2、失效层、静默 catch 门禁 0 violation。
- 待人工验收：平板横屏/展开播放页左栏进度条上方出现倍速图标；点击打开面板并切换档位；图标联动（含接续 1.5x）；进度条/控件不裁切；平板竖屏与手机回归；短窗口如仍挤压，记录裁切位置。

## 最新任务：倍速面板回退，仅保留七档刻度（已完成，待人工验收）

- 基线提交 `3d36feb` 已包含 LRC 打开方式、接续携带倍速、平板倍速入口。
- 已用 `git checkout --` 撤回未提交的面板重做：`Theme.ets` 恢复原样（不再新增 `ACCENT_BRIGHT`/`ACCENT_GLOW` 等），`PlaybackSpeedSheet.ets` 恢复原布局（大号当前倍速 + 原生 Slider + 松手/点击提交），无发光/渐变/图标/缩放/无障碍步骤描述。
- 仅保留进度条下方七档小刻度：`PLAYBACK_SPEEDS` 逐个渲染 0.5x–2.0x，10sp，当前档 `Theme.ACCENT` 加粗，其余 `Theme.TEXT_3`；刻度仅为视觉提示，不响应点击，`accessibilityLevel('no')` 避免读屏重复播报。
- 整体抬高：新增 `SPEED_SHEET_EXTRA_BOTTOM_PADDING = 24`，底部 padding 改为 `SHEET_CONTENT_BOTTOM_PADDING + 24`；`bindSheet` 底部弹层锚定屏幕底部，额外底部留白会把内容整体上移 24vp，面板顶部同步上移。
- 验证：lint 0 error（仅既存 start-window 图标建议）；build SUCCESSFUL；V1/V2、失效层、静默 catch 门禁 0 violation。
- 待人工验收：手机/平板打开倍速面板，确认原样式回归、下方七档刻度清晰且当前档高亮、内容整体上移约 24vp；拖动/点击滑块后倍速、Dock 图标同步；刻度行不裁切、读屏不重复朗读；若抬高幅度仍不合适，调 `SPEED_SHEET_EXTRA_BOTTOM_PADDING`。

## 最新任务：两个播放小组件收藏图标去圆形背景并放大（已完成，待人工验收）

- 范围：`MusicCard.ets`（桌面小组件「正在播放」，2*2）与 `MusicControlCard.ets`（「宽幅播放」，2*4）；其他小组件（大卡片/桌面歌词等）保持原样。
- 收藏图标：删除外层 `Stack` 的 `borderRadius` 与 `backgroundColor`（不再有圆形/胶囊底色）；`SymbolGlyph` 的 `fontSize`/`width`/`height` 由 `CARD_HEART_SIZE`（15vp）改为 `CARD_FAVORITE_SIZE`（先放大到原圆形 30vp，后按用户要求缩小到 24vp）；保留同尺寸 `Stack` 点击区、无障碍文案和 `cardFavorite` 调用，宽幅卡保留 `margin({ left: 8 })`。
- 清理：两个文件删除已不再使用的 `CARD_HEART_SIZE` 常量与 `WIDGET_ACCENT_SOFT` import；`WIDGET_CONTROL_BG`、`WIDGET_ACCENT`、`WIDGET_HEART_IDLE` 保留（其他按钮/图标仍在用）。
- 验证：lint 0 error（仅既存 start-window 图标建议）；build SUCCESSFUL；V1/V2、失效层、静默 catch 门禁 0 violation。
- 待人工验收：重新添加/刷新两个小组件，确认收藏心无圆形背景、心形按 24vp 显示、未收藏/已收藏两态都清晰；点击仍能切换收藏且不裁切；其他小组件不受影响。若 24vp 仍偏大/偏小，可只调这两个文件的 `CARD_FAVORITE_SIZE`。

## 最新任务：六组复用重构（已完成）

- 新增 `common/AudioTagBytes.ets`：统一 ID3 头/大小、大小写键匹配、UTF-16 数值扫描、`parseDecimalValue` 与 `forEachCustomInfo`；`TrackTagParsing`、`LoudnessTagService`、`SongInfoService` 共用，`LoudnessTagService` 删除自有 `matchesKey/parseValue/syncSafe` 实现。
- 扩展 `PathKey/FolderPath/FileUtil`：新增 `localPathOrEmpty`、`fileNameOf`、`fileExtension*`、`fileStem`、`openReadOnly*`；替换 `AudioImportStore/CloudAudioStore/MusicFolderService/SongSourceService/SongInfoService/SongSaveService/ShareService` 中的重复路径/扩展名逻辑。
- 新增 `SongNormalize` + `SongRowCodec`：`SongRepository.loadFromPrefs/load/save` 收敛为统一字段归一化与行列编解码；新增 `SongNormalize.test`。
- 扩展 `RdbUtils`：新增 `RdbRowUpdate`、`runInTransaction`、`updateRowsById`；`SongRepository.updateCoverPaths/updateTrackNumbers` 已改用。
- 新增 `AudioMetadataSession`：统一 `AVMetadataExtractor`/fd/PixelMap 生命周期；`SongInfoService.load`、`CoverFileStore.extractEmbeddedCover`、`AudioImportStore` 两处元数据读取已迁移。
- 新增 `AudioTagBytes.test`，并在 `List.test` 注册；`FolderPath/LibraryModel` 补充新工具用例。
- 验证：`devecocli check lint --incremental` 0 error；`devecocli build` BUILD SUCCESSFUL；单测仅既有 `FolderSyncGuard.test.ets` 的 `keeps_partial_scan_below_ratio` 失败；V1/V2、失效层、静默 catch、云表 schema 门禁全部通过。
- 备注：`CoverFileStore.encodePixelMapPng` 的 `await image.createImagePacker()` 为既存非 Promise await，已顺手移除以满足 lint 0 error。

## 最新任务：曲库顶部布局统一（已完成，待人工验收）

- 目标：一级/二级列表共用页级独立操作行，悬浮页头只保留渐变、标题行与 Tabs，列表不再穿过操作行与页头。
- `LibraryPageView.ets`：改为「页头占位 → 页级 `ActionRow` → Tabs 内容（`layoutWeight(1)`）」；操作行按 `detailOpen()` 切换播放全部数量、来源筛选、排序图标与管理回调；删除页面级 `pageTopPadding` 与 `linearGradientBlur`。
- `LibraryFloatingHeaderView.ets`：删除操作行块与 `showActionRow`，仅保留渐变、标题行、Tabs。
- `CategoryDetailView.ets`：删除自带 `PlayAllHeader` 及 `onCycleSource/onPlayAll/onSort/onManage`，二级页复用页级操作行。
- `LibraryRootView.ets`：删除 `topInset/emptyTopInset` 依赖，列表从操作行下方开始；空状态不再额外加顶部内边距。
- `LibraryActionRowView.ets`：删除 `textShadow`，一级/二级视觉一致。
- `Index.ets`：删除 `PLAY_ALL_BLOCK_HEIGHT`、`VisualLevel` import 与 `actionRowHeightForMode/libraryTopInset/pageTopPadding/pageHeaderFraction/floatingHeaderBlur/emptyTopInset` 等旧计算；`floatingHeaderHeight()` 改为 `rootTopInset()`。
- 基线提交：`9892372 feat: add album track sorting and refine sync feedback`；本次布局改动尚未提交。
- 验证：`devecocli build` BUILD SUCCESSFUL；`devecocli check lint --incremental` 0 error（仅既有 warning）；单测仅既有 `FolderSyncGuard.test.ets` 的 `keeps_partial_scan_below_ratio` 失败；V1/V2、失效层、静默 catch、云表 schema 门禁全部通过。
- 待人工验收：一级/二级操作行位置一致且不随列表滑动；Tab 切换时操作行固定；管理态/选歌态操作行隐藏；搜索、空状态、紧凑折叠屏标题隐藏时起点正确；页头渐变只覆盖标题+Tabs。

## 最新任务：曲库顶部菜单复用收口（已完成，待人工验收）

- `LibraryPageView.ets`：新增 `LibraryActionRowHost`，`ActionRow()` 直接绑定统一 host；删除 `detailOpen()` 的 8 处分支；`LibraryPageViewHost` 删除 `isGroupDetail/onEnterManage/onSortDetail/onManageDetail/onCycleSource/onPlayAllDetail`。
- `Index.ets`：新增 `actionRowHost` 与 `buildActionRowHost()`，一级/二级的播放全部数量、来源可见性、管理可见性、排序图标/回调统一解析；`detail` 状态在每个 host 方法内实时读取，避免缓存；`rootSortAction()` 承接原一级排序分支；`buildHeaderHost()` 删除操作行字段，`buildPageHost()` 删除详情操作行回调。
- `LibraryFloatingHeaderView.ets`：`LibraryFloatingHeaderHost` 删除操作行相关字段，悬浮页头只保留页头职责。
- `LibraryHeader.ets`：合并 `PLAYLISTS` 与根页 `else` 两个完全相同的 trailing 分支，删除 `LibraryView` import 与未使用的 `viewMode` 参数；`LibraryHeaderView` 调用同步删除该参数。
- `LibraryActionRowView` / `PlayAllHeader` / `LibraryHeaderView` / `LibraryTabs` 未改。
- 验证：`devecocli check lint --incremental` 0 error（仅既有 warning）；`devecocli build` BUILD SUCCESSFUL；单测仅既有 `FolderSyncGuard.test.ets` 的 `keeps_partial_scan_below_ratio` 失败；V1/V2 0 violation、失效层 0 violation、静默 catch 0 unmarked、云表 schema 7 表 aligned。
- 待人工回归：一级歌曲/歌单/分组页操作行；二级歌单/专辑/歌手/文件夹页操作行；返回一级后立即恢复一级数据；管理态/选歌态隐藏；Tab 切换；紧凑折叠屏。

## 最新任务：二级专辑/歌手/文件夹详情搜索（已完成，待人工验收）

- `IndexDetailPresenter.detailSongs()`：搜索过滤从歌单分支移到统一出口，歌单与歌手/专辑/文件夹详情共用 `matchesSongQuery`；分组详情也会按 `state.appliedSearchText` 过滤，`detailSongCountForUi`、`detailSources`、播放全部数量同步。
- `LibraryHeader.ets`：`groupDetail` 分支增加搜索按钮，最终为「搜索 + 布局切换」；歌单详情仍为「搜索 + 添加歌曲 + 布局切换 + 重命名」。
- `CategoryDetailView.ets`：搜索空态不再只判断歌单详情，所有二级页搜索无结果都显示「没有找到歌曲 + 清除搜索」。
- `Index.playDetailAll()`：空结果提示按状态区分：搜索中提示 `no_matching_song_title`，歌单详情提示 `playlist_has_no_songs`，分组详情提示 `no_songs_title`。
- `DetailPresenterMode.test.ets`：`DetailState` 增加 `searchText`，`makeSong` 支持标题，新增 `filters_group_detail_songs_by_search` 用例。
- 验证：`devecocli check lint --incremental` 0 error（仅既有 warning）；`devecocli build` BUILD SUCCESSFUL；单测仅既有 `FolderSyncGuard.test.ets` 的 `keeps_partial_scan_below_ratio` 失败；V1/V2、失效层、静默 catch、云表 schema 门禁全部通过。
- 待人工验收：歌手/专辑/文件夹详情搜索入口、过滤、清除、空态；专辑音轨号排序下搜索结果顺序；歌单详情搜索回归；一级根列表搜索回归；搜索中返回/切 Tab/进管理态清空搜索；紧凑折叠屏页头不挤压。

## 最新任务：从 WebDAV 导入音乐（已完成，待人工验收）

- 范围：仅 WebDAV（HTTP/HTTPS + Basic Auth）；下载到本地曲库；FTP/DLNA/SMB/SFTP/NFS 不做。
- 新增：
  - `entry/src/main/ets/model/WebDavConnection.ets`：连接/目录项/错误模型与归一化。
  - `entry/src/main/ets/common/WebDavPath.ets`：远端路径、URL 编码、href 转换、去重键、扩展名推断。
  - `entry/src/main/ets/service/webdav/WebDavXml.ets`：纯 ArkTS XML 事件扫描与 207 Multi-Status 解析（规避设备侧 `XmlPullParser` 在单测环境不回调）。
  - `entry/src/main/ets/service/webdav/{WebDavClient,HttpDownloader,WebDavConnectionStore,WebDavSecretStore,WebDavImportController}.ets`：PROPFIND、流式下载、Preferences + Asset 存储、连接/浏览/下载/导入状态机。
  - `entry/src/main/ets/pages/index/sheets/webdav/{WebDavImportSheet,WebDavConnectionListView,WebDavConnectionFormView,WebDavBrowserView,WebDavUi}.ets`。
  - `entry/src/test/{WebDavPath,WebDavXml}.test.ets` 并注册 `List.test.ets`。
  - `docs/webdav-import.md`：支持矩阵、HTTP/证书策略、架构与手工验证。
- 修改：
  - `LibraryTypes.ets` 增加 `SheetKind.WEBDAV_IMPORT`；`ImportSheet.ets` 增加「从 WebDAV 导入」入口。
  - `SheetHostView.ets` / `IndexSheetPresenter.ets` / `Index.ets` / `PlayerViewModel.ets` / `PlayerHosts.ets` 接入面板、返回手势与控制器。
  - `ImportController.ets` 抽出 `ImportSource` 与 `importSources()`；`AudioImportStore.ets` / `CacheService.ets` 增加 `logicalSourcePath` 与 `preferredTitle`。
  - 中英文 `string.json` 增加 `import_from_webdav` / `webdav_*` 文案。
  - `DetailPresenterMode.test.ets` 移除接口已不存在的 `isManageMode`；`IndexSheetPresenter.test.ets` 补 `handleWebDavImportBack`。
- 验证：
  - `devecocli build` BUILD SUCCESSFUL。
  - `devecocli check lint --incremental` 0 error（仅既有 warning）。
  - 单测新增 `WebDavPath` / `WebDavXml` 全绿；仅既有 `FolderSyncGuard.test.ets:18` 失败。
  - `check-v1-v2` 0 violation；`check-invalidation` 0 violation；`check-silent-catch` 0 unmarked。
- 手工已验证：
  - 纯 HTTP `127.0.0.1:8080`（hdc rport）与局域网 `192.168.3.14:8080` 均可连接、列目录、下载、导入。
  - 导入后标题取远端文件名（`second-tone`），不再使用临时 UUID；重复导入不新增；连接可编辑/删除；删除连接后已导入歌曲保留。
  - 错误密码保存失败时表单保留、应用不崩溃；连接重启后密码仍可用；远端文件选中后显示「清除选择」。
- 最终复验（在上述手工验证之后）：
  - `devecocli build` BUILD SUCCESSFUL。
  - `devecocli check lint --incremental` 0 error（仅既有 warning）。
  - 单测新增套件全绿；仅既有 `FolderSyncGuard.test.ets:18` 失败。
  - V1/V2、失效层、静默 catch 门禁均 0 violation / 0 unmarked。
- 注意：
  - 未新增权限、未新增 `network_config.json`、未改数据库 schema。
  - `WebDavSecretStore` 使用 Asset Store Kit；失败仅提示，不降级明文。
  - `WebDavClient` 仅 Basic Auth；自签名 HTTPS 通过 `remoteValidation: 'skip'`，默认关闭。
- 待人工验收：HTTPS 正常证书 / 自签名证书、错误密码 Toast、错误路径、取消下载、后台下载、大文件、平板布局与无障碍读屏。

## 最新修复：WebDAV 勾选状态不刷新（已完成并验证）

- 根因：选择状态在 controller 的 `selectedPaths`，但 `ForEach` 在数据数组不变时不重新执行条目 builder；行内 `CheckMark(selected: boolean)` 的 `@Builder` 值参数也不会随状态更新，所以底部「已选 N 首」变化而复选框/背景不变。
- 修复：
  - 新增 `entry/src/main/ets/model/WebDavBrowserItem.ets`：`@ObservedV2` + `@Trace selected`。
  - `WebDavImportController.entries` 改为 `WebDavBrowserItem[]`；删除 `selectedPaths`/`isSelected()`，`toggleSelect`/`selectAll`/`clearSelection`/`selectedCount`/`selectedEntries` 全部以 `item.selected` 为唯一真值。
  - `WebDavBrowserView.ets` 新增独立 `WebDavEntryRow` 组件，直接读 `this.item.selected`；`CheckMark()` 不再接收布尔参数，避免 `@Builder` 值参数不刷新。
- 验证：
  - `devecocli build` BUILD SUCCESSFUL；`check lint --incremental` 0 error；V1/V2、失效层、静默 catch 门禁均 0 violation / 0 unmarked；单测仅既有 `FolderSyncGuard.test.ets:18` 失败。
  - 模拟器截图确认：选中 `second-tone.wav` 后复选框绿色填充+对勾、行背景高亮、底部「已选 1 首」；再次点击恢复空心圆与 0 首；「全选」2 首、「清除选择」0 首。
  - 证据：`.ai/evidence/webdav-checked-2.png`、`webdav-unchecked.png`、`webdav-select-all.png`。

## 最新调整：WebDAV 导入入口图标

- `Icons.ets` 新增 `externaldrive-3` 映射到 `$r('sys.symbol.externaldrive_3')`。
- `ImportSheet.ets` 的「从 WebDAV 导入」行改用 `externaldrive-3`。
- 已 `devecocli build` BUILD SUCCESSFUL、`check lint --incremental` 0 error，并按用户要求不做 UI 测试。

## 最新修复：WebDAV 添加连接表单间距与键盘避让（已完成并验证）

- 根因：表单顶部 `headerBottomGap` 与内容顶部 padding 叠加；键盘弹起时全局 `KeyboardAvoidMode.OFFSET` 与半模态自身避让叠加，固定按钮被推到键盘上方很远，形成大空白。
- 修复：
  - `WebDavImportSheet.ets`：FORM 时 `headerBottomGap: 0`、`bottomPadding: 16`、`bottomInset: keyboardHeight`；新增 `keyboardHeight` 参数由 `SheetHostView` 透传。
  - `WebDavConnectionFormView.ets`：顶部紧贴 header（`Scroll.align(Alignment.Top)`）；表单 Scroll 只放字段，底部「取消/连接」按钮固定在 Scroll 外；`aboutToAppear` 设全局 `KeyboardAvoidMode.NONE`，`aboutToDisappear` 恢复 `OFFSET`。
  - `IndexSheetPresenter.ets` + `Index.ets`：`bindSheet` 增加 `keyboardAvoidMode`，WebDAV 使用 `SheetKeyboardAvoidMode.NONE`，其他弹层保持 `TRANSLATE_AND_SCROLL`。
- 验证（模拟器 127.0.0.1:5555）：
  - 无键盘：「名称」标签 y=409，header 底部 y=367（净空 42px≈14vp）；按钮行 2629–2776。
  - 键盘弹起：按钮行 1530–1677，键盘顶 1733（净空 56px≈19vp）；表单 Scroll 可滑动，用户名/密码/HTTPS 均可见，按钮固定不动。
  - `devecocli build` BUILD SUCCESSFUL；`check lint --incremental` 0 error；V1/V2、失效层、静默 catch 门禁 0 violation / 0 unmarked；单测仅既有 `FolderSyncGuard.test.ets:18` 失败。
  - 证据：`.ai/evidence/webdav-form-keyboard-final.png`。

## 最新调整：WebDAV 连接表单地址预览

- `WebDavConnectionFormView.ets` 新增「地址预览」框，实时显示 `http(s)://host:port/path`。
- 空 host 显示 `[ip]`；端口留空按 HTTPS 开关显示 443/80；路径为空显示 `/`，缺少前导 `/` 时自动补齐；长地址最多两行、可长按复制。
- 中英文案新增 `webdav_url_preview`（地址预览 / URL preview）。

## 最新功能：WebDAV 编辑连接页测试连接（已完成并验证）

- 范围：仅编辑连接表单显示「测试连接」；添加连接页维持「取消 / 连接」。
- `WebDavImportController.testConnection(draft, password)`：
  - 复用 `WebDavClient.connect()`（对 basePath 做 `PROPFIND Depth: 0` 并校验 Multi-Status），不保存连接、密码、Preferences 或浏览状态。
  - 密码留空时通过 `passwordFor(id)` 复用已保存密码；session 取消后不再更新 UI/toast。
  - 成功 `host.showToast('连接成功')`；失败走既有 `handleError` / `showErrorToast` 与表单 `ErrorText`。
- `WebDavConnectionFormView.ets`：
  - 抽出 `buildDraft()` 供保存与测试共用；新增 `testing` 状态与 `testConnection()`。
  - 底部固定行改为「取消 / 测试连接 / 保存」三按钮，测试按钮使用 `ACCENT_LT_GLOW` 背景 + 描边；测试期间显示 spinner 并禁用保存。
  - 保存按钮 spinner 改为只依赖 `busy`，避免测试期间误显示保存 loading。
- 验证（模拟器 127.0.0.1:5555）：
  - 编辑 LAN-NAS（密码留空）：测试成功 toast「连接成功」，表单不跳转；路径改 `/nope` 后测试显示「路径不存在」toast。
  - 测试后不保存直接关闭，重新编辑路径仍为 `/`；测试后点击保存可正常进入浏览。
  - 添加连接页无测试按钮；键盘弹起时三按钮位于键盘上方（y=1530–1677，键盘顶 1733）。
  - `devecocli build` BUILD SUCCESSFUL；`check lint --incremental` 0 error；V1/V2、失效层、静默 catch 门禁 0 violation / 0 unmarked；单测仅既有 `FolderSyncGuard.test.ets:18` 失败。
  - 证据：`.ai/evidence/webdav-test-connection-success.png`、`.ai/evidence/webdav-test-connection-failure.png`。

## 最新调整：地址预览固定显示与占位文案

- `WebDavConnectionFormView.ets`：把 `UrlPreview()` 从表单 Scroll 内移到 Scroll 与底部按钮行之间，地址预览与按钮一样始终显示；表单字段仍可独立滚动。
- 占位文案：
  - `webdav_name_placeholder`：`例如：家里的 NAS` → `家里的NAS`（英文 `Home NAS`）。
  - `webdav_path_placeholder`：`例如 /dav` → `例如/music`（英文 `For example /music`）。
- 验证（模拟器 127.0.0.1:5555）：
  - 无键盘：地址预览 y=2378–2587，按钮行 2629–2776。
  - 键盘弹起后地址预览固定在 y=1279–1488，按钮行 1530–1677（键盘顶 1733）；滚动表单时预览与按钮位置不变。
  - 截图确认名称占位显示「家里的NAS」，地址预览固定显示 `http://[ip]:80/`。
  - `devecocli build` BUILD SUCCESSFUL；`check lint --incremental` 0 error。
  - 证据：`.ai/evidence/webdav-add-placeholder-preview.png`。

## 最新调整：WebDAV 连接列表标识改图标

- `WebDavConnectionListView.ets` 连接行左侧去掉绿色胶囊「WebDAV」文字，改为 `Icon({ name: 'externaldrive-3', iconSize: 22, color: Theme.TEXT_2 })`，无背景。
- 删除仅用于胶囊的 `BADGE_PADDING_H` / `BADGE_PADDING_V` 常量；名称、地址、编辑/删除按钮布局不变。
- 模拟器截图确认：连接行左侧显示中性磁盘图标，绿色胶囊消失；`devecocli build` 成功，lint 0 error。
- 证据：`.ai/evidence/webdav-list-icon.png`。

## 最新调整：从导入菜单原地切换到 WebDAV

- 根因：`onImportWebDav` 使用 `session.closeThenOpen()`，需等导入菜单关闭的 `onDisappear` 后才重新打开 WebDAV 面板，形成两段动画和空白间隔。
- 修复：
  - `SheetHostView.ets` 的 `onImportWebDav` 改为直接 `session.show(SheetKind.WEBDAV_IMPORT)`，不再关闭整个半模态。
  - 进入 WebDAV 时设置 `webdavEntryOffset = '100%'`，页面 `onAppear` 用 `animateTo(300ms, Theme.EASE)` 滑到 `0%`；导入菜单同时用 `TransitionEffect.move(TransitionEdge.START)` 向左退出。
  - 增加一次性过渡开关与 350ms 定时器，避免影响首次打开导入菜单和正常关闭动画；`SheetHostView.aboutToDisappear` 清理定时器。
  - WebDAV 仍保持 `SheetSize.LARGE`，导入菜单仍为 FIT_CONTENT。
- 验证（模拟器 127.0.0.1:5555）：
  - 点击「从 WebDAV 导入」后 WebDAV 页立即出现，不再先关闭导入菜单；最终 `SheetPage` 高度为 LARGE（164–2832）。
  - 重新打开导入菜单仍是正常 FIT_CONTENT（1593–2832），关闭 WebDAV 正常。
  - `devecocli build` BUILD SUCCESSFUL；lint 0 error；V1/V2、失效层、静默 catch 门禁 0 violation / 0 unmarked；单测仅既有 `FolderSyncGuard.test.ets:18` 失败。
  - 证据：`.ai/evidence/webdav-inplace-entry.png`。

## 最新调整：WebDAV 保存免连通性校验、导入菜单顺序与设置 NAS 管理

- 导入菜单：ImportSheet.ets 顺序改为 导入文件 → 导入文件夹 → 同步文件夹 → 从 WebDAV 导入。
- WebDAV 保存：WebDavImportController.saveConnection() 去掉 WebDavClient.connect() 与保存后自动 loadPath('/')；只做 normalize/校验、Preferences/Asset 持久化，保存后 view = LIST。测试连接仍由「测试连接」按钮和点击连接行触发。
- 设置页：StorageSection 在「音乐文件夹」后新增「NAS管理」；SettingsPanel.NAS；新增 SettingsNasSheet 复用 WebDavConnectionListView / WebDavConnectionFormView / WebDavBrowserView，面板入口由 SettingsPage 单/双栏打开。
- SettingsPage 新增 keyboardHeight 参数，Index.ets 传入；NAS 表单底部按键盘高度抬升。
- 中英文新增 nas_management（NAS管理 / NAS management）。
- 已知限制：NAS 浏览多级目录时系统侧滑返回会关闭设置二级面板，左上角返回逐级回退。

### 自动验证

- devecocli build BUILD SUCCESSFUL。
- check lint --incremental 0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁 0 violation / 0 unmarked。
- 单测仅既有 FolderSyncGuard.test.ets:18 失败。

### 待人工验收

- 设置 → 存储：「NAS管理」位于「音乐文件夹」之后、「清除缓存」之前。
- 点击「NAS管理」：设置 Sheet 内打开连接列表；添加/编辑/测试/保存后回列表；点连接可浏览。
- 表单键盘弹起时三按钮与地址预览不被遮挡。
- 导入菜单顺序与 WebDAV 保存不联网行为。

## 最新调整：WebDAV 添加/编辑连接切换动画

- 新增 `pages/index/sheets/webdav/WebDavContentView.ets`，统一渲染连接列表、表单和浏览页。
- 列表离开/进入使用 `TransitionEffect.move(START)`；添加/编辑表单使用 `TransitionEffect.move(END)`；浏览页使用轻量 `OPACITY`。
- 动画时长 300ms，曲线 `Theme.EASE`；取消、返回、保存成功回到列表时自动反向。
- `WebDavImportSheet` 与设置页 `SettingsNasSheet` 都改用共享组件，删除重复视图切换与 fallback connection。
- 当前仅完成编译、lint、门禁与单测；切换动画尚未人工验收。

### 自动验证

- devecocli build BUILD SUCCESSFUL。
- check lint --incremental 0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁 0 violation / 0 unmarked。
- 单测仅既有 FolderSyncGuard.test.ets:18 失败。

### 待人工验收

- 导入音乐 → 从 WebDAV 导入 → 添加/编辑：表单从右推入，列表向左退出。
- 表单取消/header 返回/保存成功：反向退出，无空白闪烁或表单残影。
- 设置 → 存储 → NAS管理 → 添加/编辑：动画与导入菜单一致。
- 首次打开 WebDAV/NAS 面板时连接列表不应异常横向滑入；若出现需加一次性开关。
- 表单键盘弹起时三按钮与地址预览仍不被遮挡。

## 修复：设置页 NAS 返回手势层级

- 根因：`IndexSheetPresenter.handleWillDismiss()` 在 SETTINGS 二级面板按返回时直接 `closeSettingsPanel()`，跳过 WebDAV 的 `FORM -> LIST` / `BROWSE -> parent`。
- 修复：`IndexSheetPresenterHost` 增加 `handleSettingsPanelBack()`；`Index` 在 `SettingsPanel.NAS` 时调用 `vm.webdavImporter.handleBack()`；只有连接列表返回 false 时才关闭设置面板。
- 单测：`IndexSheetPresenter.test.ets` 新增 `handles_settings_nas_back_navigation`，覆盖内部回退不关闭设置面板、列表回退关闭面板。
- 文档已删除「系统侧滑直接关闭设置二级面板」的旧限制。

### 自动验证

- devecocli build BUILD SUCCESSFUL。
- check lint --incremental 0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁 0 violation / 0 unmarked。
- 单测仅既有 FolderSyncGuard.test.ets:18 失败。

### 待人工验收

- 设置 → 存储 → NAS管理 → 添加/编辑连接：系统返回手势回到连接列表，不退回设置主页面。
- NAS 目录浏览：返回手势先回上级目录，根目录回连接列表。
- NAS 连接列表：返回手势回设置主页面。
- 其他设置二级面板返回行为不变。

## 最新调整：导入菜单「同步文件夹」原地切换

- 新增 `SheetKind.SYNC_FOLDERS`，`IndexSheetPresenter.sheetHeight()` 设为 `SheetSize.LARGE`。
- `SheetHostView` 直接复用 `SettingsFolderSheet` 渲染同步文件夹面板，不再走 `Index.onSyncFolder()` 的 `closeThenOpen` 到设置页。
- 子页滑入状态由 WebDAV 专用泛化为 `importSubEntry*`，`beginImportSubEntry()` 同时服务 WebDAV 导入与同步文件夹：
  - 导入菜单 `TransitionEffect.move(START)` 左滑退出；
  - 目标面板 `translate 100% -> 0%`，300ms，`Theme.EASE`。
- `SheetHostView` 新增 `safeBottom` 并透传给文件夹面板；`Index` 移除 `onSyncFolder` 与 `openSettings(true)` 链路。
- 关闭同步文件夹面板直接关闭半模态，与 WebDAV 导入一致。

### 自动验证

- devecocli build BUILD SUCCESSFUL。
- check lint --incremental 0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁 0 violation / 0 unmarked。
- 单测仅既有 FolderSyncGuard.test.ets:18 失败。

### 待人工验收

- 导入音乐 → 同步文件夹：导入菜单左滑、音乐文件夹面板右滑，无空白间隔。
- 导入音乐 → 从 WebDAV 导入：动画与之前一致。
- 文件夹列表、同步全部、移除文件夹功能正常；底部按钮不被手势条遮挡。
- 关闭文件夹面板直接关闭半模态，不跳设置页。

## 最新调整：WebDAV 连接表单字段分组

- `WebDavConnectionFormView.ets` 新增 `GROUP_PADDING=12`、`GROUP_FIELD_GAP=10`。
- 名称字段独立在顶部；服务器地址、端口、路径包进第一张卡片组；用户名、密码包进第二张卡片组。
- 两张卡片统一使用 `Theme.WHITE_045` 背景、`Theme.R_CARD` 圆角、`Theme.HAIRLINE_WIDTH` + `Theme.STROKE` 边框、12 内边距。
- HTTPS/自签名开关、错误文本保持在两组下方；地址预览与底部三按钮位置不变。
- 字段逻辑、校验、键盘避让、保存/测试连接未改。

### 自动验证

- devecocli build BUILD SUCCESSFUL。
- check lint --incremental 0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁 0 violation / 0 unmarked。
- 单测仅既有 FolderSyncGuard.test.ets:18 失败。

### 待人工验收

- 添加/编辑连接：服务器地址、端口、路径在同一张卡片内；用户名、密码在第二张卡片内。
- 名称字段独立；HTTPS/自签名开关在两组下方。
- 深色/浅色主题下卡片与输入框对比度可接受。
- 键盘弹起时底部三按钮和地址预览不被遮挡；Scroll 正常。

## 最新调整：WebDAV 表单组内连体输入行

- 新增 `GroupedField` Builder：左侧字段名固定 88 宽，右侧透明 `TextInput` 占满剩余宽度。
- 服务器组改为地址/端口/路径三行；账号组改为用户名/密码两行；组内行间用 `Divider` 分隔，末行无分隔线。
- 行高 52，左右内边距 16；卡片去掉内部 padding/gap，并加 `clip(true)`。
- 移除两组内每个字段的 `WHITE_06` 胶囊背景和独立边框；名称字段、HTTPS/自签名开关、地址预览、底部三按钮保持不变。

### 自动验证

- devecocli build BUILD SUCCESSFUL。
- check lint --incremental 0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁 0 violation / 0 unmarked。
- 单测仅既有 FolderSyncGuard.test.ets:18 失败。

### 待人工验收

- 添加/编辑连接：服务器地址、端口、路径三行紧贴，行间有细分隔线；用户名、密码同理。
- 点击各行可正常聚焦输入；密码仍隐藏。
- 英文长标签不截断，长路径占位符不溢出。
- 深色/浅色主题下卡片、标签、输入框、分隔线可辨识。
- 键盘弹起时底部三按钮与地址预览不被遮挡。

## 修复：连接表单账号输入被键盘遮挡

- `WebDavConnectionFormView` 增加 `Scroller` 与 `accountFieldFocused`；`Scroll(this.formScroller)`。
- `GroupedField` 增加 `scrollOnFocus` 参数：用户名/密码传 `true`，服务器地址/端口/路径传 `false`。
- 账号字段聚焦时 `scrollEdge(Edge.Bottom)`；`Scroll.onAreaChange` 在键盘导致视口高度变化后，如果账号字段仍聚焦则再次滚动。
- 不改 `KeyboardAvoidMode.NONE`、`bottomInset`、底部按钮和地址预览结构。

### 自动验证

- devecocli build BUILD SUCCESSFUL。
- check lint --incremental 0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁 0 violation / 0 unmarked。
- 单测仅既有 FolderSyncGuard.test.ets:18 失败。

### 待人工验收

- 添加/编辑连接 → 点用户名：键盘弹起后用户名与密码可见。
- 点密码：密码行不被键盘遮挡，底部三按钮仍在键盘上方。
- 用户名 ↔ 密码切换时滚动保持正确。
- 点服务器地址/端口/路径不产生无意义滚动。
- 导入菜单 WebDAV 与设置页 NAS管理两个入口表现一致。

## 最新调整：返回图标改为 chevron_backward

- `Icons.ets` 的 `'back'` 映射由 `sys.symbol.chevron_left` 改为 `sys.symbol.chevron_backward`。
- 影响所有使用 `iconName: 'back'` 的返回按钮：SheetHeader（含编辑/添加连接页）、LibraryHeader 曲库二级页。
- 播放页左上角仍使用 `iconName: 'chevron-down'` → `sys.symbol.chevron_down`，未改动。
- 尺寸、颜色、背景、热区和点击行为不变。

### 自动验证

- devecocli build BUILD SUCCESSFUL。
- check lint --incremental 0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁 0 violation / 0 unmarked。
- 单测仅既有 FolderSyncGuard.test.ets:18 失败。

### 待人工验收

- 编辑/添加连接页左上角返回图标为 chevron_backward，视觉大小正常。
- 其他半模态返回、曲库二级页返回同步变化，无空白或错误符号。
- 播放页左上角仍是 chevron_down 收起按钮。

## 新增功能：NAS 文件夹下载镜像同步

- 新增 `model/WebDavSyncFolder.ets`、`service/webdav/WebDavSyncFolderStore.ets`、`WebDavFolderScanner.ets`、`WebDavFolderSyncController.ets`。
- 同步源存 Preferences `nightsea_webdav_sync`；记录 connectionId、远端路径、显示名、自动同步开关、lastSyncAt。
- 扫描：逐目录 PROPFIND Depth:1，递归收集音频和同名 `.lrc`；目录/文件上限 500/5000，任一目录失败标记不完整。
- 同步：新增下载并入库；变化文件用原歌曲 id `refreshAudioFromFolder`；完整扫描成功后按 `sourcePath` 前缀删除缺失歌曲；空扫描/部分扫描/取消时禁止删除。
- 自动同步：`PlayerViewModel` 初始化同步控制器；本地文件夹自动同步完成后调用 `webdavSync.syncAuto()`，启动/回前台复用现有调度。
- UI：WebDAV 浏览页 PathRow 增加「同步此文件夹」；连接列表下方增加同步源卡片，支持立即同步/取消、自动同步开关、移除时保留或删除本地歌曲。
- 已下载歌曲仍为本地播放；不引入在线流播。

### 自动验证

- devecocli build BUILD SUCCESSFUL。
- check lint --incremental 0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁 0 violation / 0 unmarked。
- 单测：新增 `WebDavSyncFolder.test.ets` 通过；仅既有 FolderSyncGuard.test.ets:18 失败（占位预期失败）。

### 待人工验收

- WsgiDAV 选择一个含子目录的文件夹 → 同步此文件夹：递归下载、进度、曲库入库。
- 服务器新增/修改/删除文件后手动同步：增量更新、原歌曲 id 保留、完整扫描后才删除。
- 断网/错误密码/空目录：不删除已有歌曲，提示失败或保留。
- 自动同步开关、启动/回前台静默同步。
- 移除同步源：保留本地歌曲 / 同时删除本地副本两种分支。
- 导入菜单 WebDAV 与设置页 NAS管理两个入口的同步源列表一致。
- 当前未引入远端 lrc 覆盖保护；仅在新增/变化音频时导入同名 lrc，避免覆盖用户手动歌词。
- 已知限制：远端改名/移动按删除+新增处理，歌曲 id/歌单关系不保留；同名 lrc 只在音频新增/变化时导入，未做歌词覆盖保护。

## 最新功能：NAS 标签及内嵌标签页

- `LibraryView` 新增 `NAS = 5`，`VIEW_TABS` 与 `DEFAULT_TAB_ORDER` 追加 `tab_nas`；旧五标签顺序加载时自动补齐。
- `LibraryViewState` 与 `Index` 的按 mode 索引数组扩展到 6 项。
- `PlayerViewModel` 新增 `nasImporter`，使用独立 `webdav-tab` 临时目录；`WebDavImportController` 新增 `ensureOpen`、`refreshConnections`、端点变化重置浏览态。
- 新增 `pages/index/components/NasTabView.ets`，内嵌复用 `WebDavContentView` 的连接列表、表单、目录浏览、下载导入和同步文件夹。
- `WebDavConnectionFormView` / `WebDavContentView` 增加 `embedded`；标签页表单保留全局键盘 OFFSET，不锁 NONE。
- `LibraryPageView` 的 NAS 分支隐藏歌曲操作行，并处理 mini player / 安全区底部留白；表单态禁止 Tab 跟手切换。
- `LibraryHeader` 在 NAS 根页只保留设置按钮，浏览/表单态只保留返回与标题；`Index` 补齐标题和系统返回。
- 设置页关闭后刷新 NAS 标签页连接列表；删除/修改活动连接时回到连接列表。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁：0 violation / 0 unmarked（321 files）。
- 单测：新增 `LibraryTabs` 用例通过；仍仅既有 `FolderSyncGuard.test.ets:18` 失败。
- 模拟器启动无业务崩溃；错误日志仅为模拟器媒体/图形噪声。

### 待人工验收

- 顶栏右滑找到 NAS 标签；长按拖动排序，重启后顺序保持。
- NAS 根页：连接列表与同步源显示正常，歌曲操作行/搜索/导入/布局按钮不出现。
- 添加/编辑连接：表单在页面内，键盘弹起时底部按钮可见；保存/返回回到连接列表。
- 浏览目录：头部显示连接名，返回逐级回退；下载导入、同步此文件夹正常。
- 迷你播放器存在时，NAS 底部操作条和列表不被遮挡；切到其他标签/设置页后返回状态正确。

## 最新调整：NAS 浏览列表改用默认封面

- 实测 `AVMetadataExtractor.setUrlSource` + `fetchAlbumCover` 对网络 MP3/FLAC 返回 `Media format unsupported or demuxer parsing failed`，无法稳定读取远端内嵌封面。
- 按用户要求取消 NAS 远端封面获取：删除 `WebDavCoverService`、`WebDavCoverSource`、`WebDavClient.coverSource()`、`CacheService.saveCoverPixelMap()`、`WebDavBrowserItem.coverPath` 以及控制器滚动请求逻辑。
- `WebDavBrowserView` 的音频行改为 `CoverArt({ path: '', dimension: 44, ... })`，统一显示应用默认封面；目录行仍显示文件夹图标。
- 不再产生 NAS 封面网络请求，也不会下载音频做本地封面解析。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V2 门禁通过；待最终复跑门禁与单测。

### 待人工验收

- NAS 浏览目录：音频行显示默认封面，目录行显示文件夹图标。
- 切换目录、滚动、断网时列表不闪烁、不发起封面请求；下载导入/同步文件夹不受影响。

## 最新调整：NAS 列表复用 ListSurface 与下拉刷新

- `ListSurface` 新增可选 `pullToRefresh`、`refreshing`、`contentEndOffset`、`space`、`onRefresh`；默认关闭，不影响 `PlaylistSongEditor`。
- `WebDavConnectionListView` 从 `Scroll + Column` 改为 `ListSurface + ListItem`，支持下拉重载连接列表。
- `WebDavBrowserView` 从私有 `List` 改为 `ListSurface`，支持下拉刷新当前远端目录；保留 PathRow、错误条、下载/导入进度条和底部操作条。
- `WebDavImportController` 新增 `refreshCurrentPath()`，只在 IDLE 阶段重新列当前目录。
- NAS 页面左右/顶部/底部安全区仍由 `NasTabView` 统一处理，ListSurface 传 0 内边距避免双重留白。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁：321 文件，0 violation / 0 unmarked。
- 单测：仅既有 `FolderSyncGuard.test.ets:18` 失败。
- 最新包已安装并启动；启动无新增业务异常日志。

### 待人工验收

- NAS 连接列表下拉：刷新后连接与同步源仍显示，列表不重复。
- 远端目录下拉：当前路径重新加载，返回/进入目录正常；LISTING 期间不会并发刷新。
- NAS 列表滚动、边缘渐隐、底部安全区和迷你播放器留白正常。
- `PlaylistSongEditor` 的列表滚动、内边距、字母索引无回归。

## 最新调整：NAS 标签页改为只读两级浏览

- `WebDavContentView` / `WebDavConnectionListView` / `WebDavBrowserView` / `WebDavEntryRow` 增加 `readOnly` 参数；默认 false，导入菜单和设置 NAS 半模态保持完整功能。
- NAS 标签页传入 `readOnly: true`：
  - 第一层只显示已保存连接（名称+地址），隐藏添加、编辑、删除、同步文件夹区块和空态添加按钮。
  - 点连接进入远端目录；第二层只显示文件夹和歌曲，隐藏同步、全选/清除选择、复选框、下载导入和进度条。
  - 文件夹仍可进入；歌曲只展示名称、大小和默认封面，点击不执行操作。
- 两个层级仍保留下拉刷新和 `ListSurface` 的滚动/边距框架。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁：321 文件，0 violation / 0 unmarked。
- 单测：仅既有 `FolderSyncGuard.test.ets:18` 失败。
- 最新包已安装并启动。

### 待人工验收

- NAS 第一层：仅连接行，无添加、编辑、删除、同步文件夹。
- 点连接进入子页：只显示文件夹/歌曲，无复选框、全选、同步此文件夹、下载导入和进度条。
- 文件夹可进入，歌曲点击无动作；返回逐级正常。
- 导入菜单 WebDAV 与设置 NAS 管理仍保留添加/编辑/删除/同步/选择/下载导入完整功能。
