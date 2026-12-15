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

## 最新调整：NAS 标签页完全复用曲库架构

- 删除 `NasTabView`；NAS 根页/二级页统一走 `LibraryPageView` 的 `LibraryRootView + CategoryDetailView + Tabs + 悬浮页头 + 操作行 + ManageBar`。
- 新增 `NasLibraryAdapter`：
  - 连接映射为 `SongGroup`（名称、地址、驱动器图标、不显示歌曲数）；
  - 远端条目映射为 `Song`，文件夹/音频用通用前置图标区分；
  - 维持稳定对象缓存，目录切换时释放旧条目。
- 根页使用完整标准页头（搜索、导入、列表/网格、设置）；二级页使用标准分组详情页头（返回、标题、搜索、布局）。
- 操作行隐藏播放全部，保留排序；二级页保留标准管理入口。
- 二级页支持标准多选：长按音频进入管理，全选只选音频，`ManageBar` 仅显示「下载并导入」。
- 文件夹始终进入下一层；进入文件夹会退出管理并清空选择；音频普通点击不响应。
- `WebDavImportController` 增加 `browseOnly`、`closeBrowse()`、`downloadEntries()`；NAS 认证失败不再打开表单；目录读取失败补 toast。
- 移除 WebDAV 导入/设置视图的 `readOnly`/`embedded` 分支，导入菜单与设置 NAS 管理恢复完整功能。
- 删除 NAS 专用 `nasBottomInset`、`viewMode` 页头分支、`nasDetailOpen()`、返回/标题特判。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁：321 文件，0 violation / 0 unmarked。
- 单测：新增 `NasLibraryAdapter.test.ets` 通过；仅既有 `FolderSyncGuard.test.ets:18` 失败。
- 模拟器实测：
  - NAS 根页显示标准页头、连接行（tencent + 地址）、仅排序操作行；
  - 搜索无匹配显示标准空态，且不出现播放全部；
  - 二级页显示标准返回/标题/搜索/布局与音频行；
  - 长按进入管理，全选选中 3 个音频，底部仅「下载并导入」；
  - 下载导入 1 首成功，曲库歌曲数 2→3；
  - 设置内 NAS 管理页仍显示添加连接、同步文件夹等完整入口。

### 待人工验收

- NAS 根页搜索/排序/列表网格切换/设置/导入入口。
- 二级页文件夹进入、逐级返回、下拉刷新、长按多选与下载导入。
- 文件夹行在管理态不可选、点击仍进入下一层。
- 设置与导入菜单的 WebDAV 增删改、同步文件夹、选择下载无回归。

## 最新调整：WebDAV 新增连接默认 HTTPS

- `WebDavImportController.startAdd()` 新建草稿设置 `useTls = true`，新增连接默认 HTTPS。
- 表单协议开关由「使用 HTTPS」改为「使用 HTTP」：
  - 默认关闭 = HTTPS，URL 预览 `https://[ip]:443/`；
  - 开启 = HTTP，URL 预览 `http://[ip]:80/`，显示明文传输警告；
  - 开启 HTTP 时自动清除 `allowSelfSigned`，切回 HTTPS 时自签名选项恢复。
- 编辑连接继续读取已保存协议：已有 HTTP 连接进入编辑页仍显示 HTTP，保存后协议不变。
- 中英文资源新增 `webdav_http`，移除 `webdav_https`。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁：321 文件，0 violation / 0 unmarked。
- 单测：仅既有 `FolderSyncGuard.test.ets:18` 失败。
- 模拟器实测：
  - 添加连接默认「使用 HTTP」关闭，预览 `https://[ip]:443/`，自签名选项可见；
  - 开启 HTTP 后预览 `http://[ip]:80/`，显示明文警告，自签名选项隐藏；
  - 切回 HTTPS 后恢复自签名选项；
  - 编辑已有 HTTP 连接 tencent，预览保持 `http://118.89.197.246:8080/`。

## 最新任务：NAS 远端音频在线播放（已完成，待人工验收）

### 实现

- 新增 `service/webdav/WebDavStreamSource.ets`：`url` + Basic Auth `headers` + `allowSelfSigned`。
- `WebDavClient.streamSource()` 只构造 URL 与 Authorization 头，不发请求；`WebDavImportController.resolveStreamSource()` 按连接解析。
- `Song` 新增仅内存字段 `onlineOnly` / `remoteConnectionId`；`NasLibraryAdapter` 映射的远端歌曲全部标记 `onlineOnly`，不写入本地曲库。
- `AudioService.loadOnline()`：`media.createMediaSourceWithUrl()` + `player.setMediaSource()`；跳过本地 fd、响度学习、投播，播放中切换会先停止投播。
- 新增 `OnlinePlaybackQueue`：内存队列，支持顺序/随机/单曲循环；应用重启不恢复。
- `PlayerViewModel` 在线会话：点 NAS 音频播放当前可见目录队列；`currentIndex = -1`，`currentSong()` 优先返回在线歌曲；上一首/下一首/播完自动切歌/错误跳歌均走在线队列；切到本地歌曲自动退出在线模式。
- 在线能力裁剪：禁止收藏、加入/移出播放队列、保存队列、上传、分享、另存为、歌词页、桌面歌词、歌曲信息菜单、播放页更多菜单、应用接续；不写播放次数与本地进度。
- 播放页/歌词页/迷你播放器/队列面板在线时隐藏收藏、菜单、歌词入口与队列编辑；队列面板只读展示。
- `PlayerStageView` 在线时走单页分支：不创建歌词页/Swiper，顶部双点指示器隐藏；横屏分栏也不显示歌词栏。退出在线后恢复普通播放页/歌词页。
- 失败提示：`online_playback_unavailable`、`online_playback_failed`；自签名 HTTPS 直接提示 `webdav_stream_self_signed_unsupported`，需下载导入后播放。
- 新增 `entry/src/test/OnlinePlayback.test.ets`（流地址/Basic Auth、顺序/单曲队列、无效起始）；`NasLibraryAdapter.test.ets` 增加在线标记断言。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning；`QueueSheet` 新增可复用组件性能警告）。
- V1/V2、失效层、静默 catch 门禁：323 文件，0 violation / 0 unmarked。
- 单测：331 个用例，仅既有 `FolderSyncGuard.test.ets:18` 失败；`online_playback` 四个用例全部通过。
- 模拟器实测：
  - 点 NAS 音频后立即出声，播放页时长/进度正常；
  - 播放页仅保留返回与播放控制，无收藏/更多、无双点指示器，横向滑动不会进入歌词页；
  - 队列面板显示 3 首在线歌曲，无保存/清空/行删除；
  - 点队列行切歌成功；播放结束自动下一首；队列末尾停止；
  - 暂停/继续正常；切到本地歌曲后退出在线模式，本地队列恢复保存/清空/删除能力。

### 已知限制 / 待人工验收

- 在线播放依赖服务器支持 Range；拖动进度能否 seek 取决于 WebDAV 服务端。
- 自签名证书 HTTPS 无法在线播放（AVPlayer 不提供跳过校验），提示后需下载导入。
- 在线播放不恢复、不接续、不写播放统计；重启后回到本地队列。
- 人工验收：长按下载导入仍正常、文件夹进入与返回、NAS 搜索/排序影响在线队列顺序、暂停/上下首/自动切歌、在线→本地切换。

## 最新任务：NAS 远端音频元数据补全（已完成，待人工验收）

### 实现

- `AudioMetadataSession.openUrl()`：使用 `media.createAVMetadataExtractor().setUrlSource(url, headers)` 直接读取远端元数据，支持 Basic Auth headers。
- 新增 `service/webdav/WebDavOnlineMetadataController.ets`：按可见范围懒加载，最多 2 并发，去重；目录切换/刷新时 `reset()` 丢弃旧结果；extractor/PixelMap 均释放。
- 新增 `HttpRangeReader`：带 Basic Auth 的 HTTP Range 读取，服务器不支持 Range 或返回非 206 时安全放弃。
- `Id3CoverParsing.ets` 扩展为同时解析 ID3v2 文本与封面：`TIT2/TPE1/TALB/TLEN`、`APIC/PIC`，支持 ID3v2.2/2.3/2.4。
- 新增 `Mp3DurationParsing.ets`：无 `TLEN` 时用首帧码率估算 CBR 时长；存在 Xing/Info 帧数时按帧数计算。实测三首样本 `duration=10031ms`。
- 适配器新增 `metadataTarget()` / `applyMetadata()` / `markMetadataAttempted()`：
  - 跳过文件夹、已尝试、已缓存和非在线歌曲；
  - 结果按 `songId + size + modifiedAt` 缓存，刷新同一目录后重建 `Song` 时自动回填；
  - 结果必须匹配当前远端条目的 `size/modifiedAt`，过期结果不覆盖；
  - 只覆盖非空字段，保持 `Song` 对象稳定，使用 `detailSources.notifyRange()` 刷新可见行；
  - 元数据回调前先 `setItemsIfChanged(detailSongs)` 校正刷新期间可能残留的旧数据源对象。
- `Index.onDetailVisibleRange` 在 NAS 模式下取当前可见范围 + 4 行预取；打开连接、进入文件夹、刷新、切离 NAS、关闭详情都会 reset/dispose。
- 新增临时封面缓存：`CoverFileStore.saveTransientCover()` 写入内容哈希封面文件但不写封面来源索引；临时文件名对远端 songId 做安全化，避免 `: /` 非法路径。
- `PlayerViewModel.saveOnlineCover()` / `notifyOnlineCoverChanged()` 供元数据控制器使用。
- 新增 `Id3CoverParsing.test.ets`，扩展 `NasLibraryAdapter.test.ets`；`List.test.ets` 注册。

### 关键实测结论

- 当前模拟器 + HTTP NAS 上，`AVMetadataExtractor.setUrlSource` 的 `fetchMetadata()`/`fetchAlbumCover()` 返回：
  - `metadata failed: Media format unsupported or demuxer parsing failed`；
  - `no embedded cover`。
- 已确认 ID3 Range 兜底可用：
  - 三首 MP3 的标题、歌手、专辑、封面全部显示；
  - 封面来自内嵌 ID3，未下载整首音频；
  - 播放页/队列面板使用相同元数据，播放不中断。
- 因此当前实现是「系统 URL 元数据优先，MP3 ID3 兜底」；非 MP3 若系统 URL 元数据失败，仍会回落文件名（封面默认）。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁：327 文件，0 violation / 0 unmarked。
- 单测：341 个用例，仅既有 `FolderSyncGuard.test.ets:18` 失败；新增 `nas_library_adapter` 三条、`id3_cover_parsing` 三条、`mp3_duration_parsing` 四条全部通过。
- 模拟器实测：
  - NAS 目录首次加载后，3 行从文件名更新为内嵌标题/歌手/专辑并显示封面；
  - 在线播放页显示新标题/歌手/封面；队列面板三首均为元数据；
  - 播放、暂停、自动切歌正常；无 E 级日志；
  - 下拉刷新后 3 行仍保持元数据/封面（缓存回填，无需重复请求）。
- 证据截图：`.ai/evidence/nas-metadata-list.png`、`nas-metadata-player.png`、`nas-metadata-queue.png`、`nas-metadata-refresh.png`。

### 已知限制 / 待人工验收

- 系统 URL 元数据对 HTTP MP3 的失败会打印 `AudioMeta` warning（每个可见文件一次），不影响 ID3 兜底。
- ID3 兜底仅覆盖 MP3；FLAC/OGG/MP4 若系统 URL 元数据失败，文本/封面不会进一步解析。
- ID3 时长优先用 `TLEN`；缺失时按首帧码率估算（CBR），VBR 无 Xing 信息时可能偏差；播放器实际时长仍以 AVPlayer 回调为准。
- 服务器必须支持 Range 才能取 ID3 封面；不支持时文本仍可能由系统提取，封面保持默认。
- 人工验收：快速滚动不重复请求、下拉刷新保持元数据、进入子文件夹再返回、长按下载导入、不同 NAS 协议（HTTP/HTTPS）与无标签文件。

## 最新任务：NAS 在线播放歌词页（已完成，待人工验收）

### 实现

- 新增 `viewmodel/controllers/OnlineLyricsMemory.ets`：在线歌词仅会话内保存，最多 32 首，含内存 miss；重启 App 后清空。
- `LyricsController`：
  - `LyricsHost` 增加 `getCurrentSong`；`refreshLyrics()` / `ensureLyricsForCurrent()` 不再依赖 `currentIndex`，在线歌曲可检索。
  - 在线歌词读写走内存，不调用歌词文件缓存；在线跳过云端歌词读取与保存；来源偏好仅本地歌曲使用。
  - 在线 miss 仅内存保存；重试/元数据晚到可清除 miss。
- `PlayerStageView`：删除在线单页分支，恢复普通播放页 + 歌词页 Swiper、双点指示器和平板分栏歌词。
- `Index`：在线 `openPlayer` / `openLyrics` 都确保歌词；顶部双点恢复；NAS 元数据回调时若当前在线歌曲无歌词，清 miss 并触发检索。
- `LyricsPage`：在线无歌词时显示失败文案与「重新搜索」按钮；收藏/歌词源菜单/编辑能力仍隐藏。
- 新增 `entry/src/test/OnlineLyricsMemory.test.ets` 并注册 `List.test.ets`。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁：328 文件，0 violation / 0 unmarked。
- 单测：345 个用例，仅既有 `FolderSyncGuard.test.ets:18` 失败；`online_lyrics_memory` 四条全部通过。
- 模拟器实测：
  - NAS 在线播放页恢复双点指示器，可横滑进入歌词页；
  - 歌词页使用 NAS 元数据（webdav 雨后午后）检索网易云/QQ/LRCLIB；
  - 三源均无结果时显示「暂无歌词」+「重新搜索」；
  - 点击重试重新发起检索（日志确认 00:25:40 新一轮请求）；无崩溃、无 E 级日志。
- 证据截图：`.ai/evidence/nas-online-lyrics-player.png`、`.ai/evidence/nas-online-lyrics-empty-retry.png`。

### 已知限制 / 待人工验收

- 在线歌词不落盘、不写云同步；重启 App 后重新检索。
- NAS 示例曲为自制音频，在线歌词源无匹配；验收以页面/空态/重试正常为准，真实歌曲用于验证命中滚动。
- 在线仍不提供收藏、歌曲信息、歌词源选择、offset/清除或分享。
- 人工验收：真实歌曲歌词命中与滚动、无歌词重试、返回列表再进入同一首走会话缓存、重启后重新检索、平板分栏歌词、本地歌词回归。

## 最新任务：在线歌词菜单按钮（已完成，待人工验收）

### 实现

- `PlayerDock` / `LyricsPage`：在线播放也显示歌词菜单按钮；Index 允许在线歌曲打开歌词菜单。
- `OnlineLyricsMemory`：新增来源记录 `getSource` 与 `forget`，容量淘汰同步清理来源。
- `LyricsController`：
  - 在线换源：`searchOnlineLyricsSource()`，网易云/QQ/LRCLIB 结果只写会话内存，不写缓存/云端/来源偏好。
  - 在线偏移：`setLyricsOffset()` 对在线歌词使用 `writeLrcOffset` 改写内存内容并立即重载；`readLyricsOffset()` / `isLyricsOffsetAvailable()` 同时支持在线歌词。
  - 在线清除：`clearOnlineLyrics()` 清内存并标记 miss，保留空态重试；本地清除逻辑不变。
  - 新增 `lyricsContent()` / `onlineLyricsSource()` 供菜单读取。
- `PlayerViewModel.bumpLyricsSourceVersion()`：在线来源从内存读取，换源后菜单勾选/高亮可刷新。
- `SongActionSheet`：在线显示「歌词来源（三源）/歌词偏移/桌面歌词/清除」，隐藏「本地 LRC/云同步」；来源高亮与 offset 状态读取在线内存。
- `OnlineLyricsMemory.test.ets`：补充来源保存/覆盖/forget 断言。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁：328 文件，0 violation / 0 unmarked。
- 单测：345 个用例，仅既有 `FolderSyncGuard.test.ets:18` 失败；`online_lyrics_memory` 四条全部通过。
- 模拟器实测：
  - 在线歌词页菜单按钮可见，点击打开「歌词」面板；
  - 面板显示歌词来源、歌词偏移、桌面歌词；
  - 来源子菜单仅显示网易云/QQ/LRCLIB/清除，本地 LRC/云同步已隐藏；
  - 点网易云后日志出现 `manual source miss: netease`，确认在线换源路径生效。
- 证据截图：`.ai/evidence/nas-online-lyrics-menu-button.png`、`nas-online-lyrics-menu.png`、`nas-online-lyrics-sources.png`。

### 已知限制 / 待人工验收

- 示例音频三源均无歌词，无法在模拟器上验证在线 offset/桌面歌词的真实时间轴效果；代码路径已接入。
- 在线歌词、来源、offset 仍仅内存，重启后全部丢失。
- 在线隐藏本地 LRC/云同步；本地歌曲菜单行为不变。
- 人工验收：真实歌曲三源换源与来源勾选、在线 offset、清除、桌面歌词开关、重启后不恢复、本地菜单回归。

## 最新修复：NAS OGG/FLAC 元数据兜底（已完成并设备验证）

### 根因

- MatePad Pro 13（模拟器 `127.0.0.1:5557`）NAS 目录中两首缺失元数据的文件是：
  - `小さな恋のうた - 新垣结衣_H.ogg`
  - `銀の龍の背に乗って - 中島みゆき.flac`
- 系统 `AVMetadataExtractor.setUrlSource` 对当前 HTTP NAS 返回：
  `Media format unsupported or demuxer parsing failed`。
- `WebDavOnlineMetadataController` 的标签兜底只判断 `.mp3`，OGG/FLAC 即使有内嵌标签也不会进入解析，因此标题/歌手/专辑保持文件名、连接名与文件大小。

### 实现

- 新增 `service/audio/AudioTagModels.ets`：`AudioCoverData`、`AudioTagInfo`。
- `Id3CoverData` 改为继承 `AudioCoverData`，保持 `parseId3Tag`/测试兼容。
- 新增 `service/audio/VorbisCommentParsing.ets`：
  - 纯函数 UTF-8 解码（规避单测环境 `TextDecoder` 返回空串）。
  - 纯函数 Base64 解码（规避单测环境 `Base64Helper` 返回空）。
  - `TITLE/ARTIST/ALBUM/ALBUMARTIST`、`METADATA_BLOCK_PICTURE`、`COVERART/COVERARTMIME`。
  - FLAC PICTURE 解析，优先 front cover。
- 新增 `service/audio/FlacMetadataParsing.ets`：`STREAMINFO` 时长、`VORBIS_COMMENT`、`PICTURE`；截断时返回 `requiredBytes`。
- 新增 `service/audio/OggMetadataParsing.ets`：Ogg page/lacing、跨页 packet、Vorbis/Opus identification、comment packet；尾部 granule 计算 Vorbis/Opus 时长。
- `WebDavOnlineMetadataController`：
  - 按扩展名分发 `mp3/flac/ogg/oga/opus`；
  - FLAC/OGG 从 512KB 起按需扩读，上限 8MB；
  - OGG 额外读尾部 128KB 取时长；
  - 系统元数据优先，只补空字段；
  - 通用 `saveEmbeddedCover`；
  - 新增 `tag fallback ext=... found=... title=... artist=... album=... duration=... cover=...` 日志。
- `HttpRangeReader` 增加非 206/非 ArrayBuffer 的警告日志。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁：332 文件，0 violation / 0 unmarked。
- 单测：356 个用例，355 通过；仅既有 `FolderSyncGuard.test.ets:18` 失败；新增 `flac_metadata_parsing` 六条、`ogg_metadata_parsing` 五条全部通过。
- `entry/src/test/List.test.ets` 已注册 `FlacMetadataParsing.test`、`OggMetadataParsing.test`。

### 设备实测（MatePad Pro 13）

- 修复前截图：两行显示 `.ogg`/`.flac` 文件名，系统元数据失败。
- 修复后：
  - OGG：`小さな恋のうた` / `新垣结衣` / `小さな恋のうた`，时长 5:24；该文件无内嵌封面，日志 `cover=0`。
  - FLAC：`銀の龍の背に乗って` / `中島みゆき` / `中島みゆき・21世紀ベストセレクション『前途』`，时长 6:15，内嵌封面正常显示。
- 在线播放页展示相同标题/歌手/封面/时长；OGG 还成功匹配到在线歌词。
- 下拉刷新后两首元数据仍保持（缓存回填）。
- MP3 `webdav 霓虹夜曲` 仍显示内嵌标题/歌手/封面，无回归。
- 证据截图：`.ai/evidence/nas-ogg-flac-before.png`、`nas-ogg-flac-after.png`、`nas-ogg-flac-player.png`、`nas-metadata-mp3-regression.png`。

### 已知限制 / 待人工验收

- 若 OGG/FLAC 文件本身没有 Vorbis Comment/PICTURE，仍只能回退文件名；无法伪造不存在的标签。
- OGG 内嵌封面依赖 `METADATA_BLOCK_PICTURE` 或 `COVERART`；该示例 OGG 没有封面。
- FLAC/OGG 标签读取上限 8MB；超大封面会放弃封面，文本/时长仍可用。
- OGG 时长依赖文件尾部 Range 与最后 page granule；服务器不支持 Range 时可能时长为 0。
- 待人工验收：更多真实 OGG/Opus/FLAC 文件、嵌入式封面、下拉刷新、切歌、在线播放页/队列、长按下载导入。

## 最新功能：NAS 在线歌曲联网封面兜底（已完成并设备验证）

### 实现

- 新增 `service/webdav/OnlineCoverSearchPolicy.ets`：`shouldSearchOnlineCover()`。
  - 已有封面、标题/歌手为空、标题仍是文件名、歌手仍是 NAS 路径/连接名时禁止搜索。
- `WebDavOnlineMetadataController`：
  - 文字元数据 `onMetadata` 后再入队，异步补封面，不阻塞列表。
  - 新增串行封面搜索队列（`coverQueue`、`coverQueued`、`coverSearching`），复用元数据 `generation` 丢弃旧目录结果。
  - 调用 `CoverService.getInstance().fetchCover(title, artist, durationMs, collection)`，沿用网易云 → QQ → iTunes。
  - `collection` 仅在专辑不是文件大小回退值时传入。
  - 搜索结果解码为 PixelMap，经 `host.saveCover` → `PlayerViewModel.saveOnlineCover` → `CoverFileStore.saveTransientCover` 写临时封面。
  - 封面命中后第二次 `onMetadata({ coverPath })`，复用列表/播放页/迷你播放器刷新。
  - 日志：`online cover search hit/miss`。
- 不修改 `CoverService`、`CoverController`、`CoverFileStore`、`Index`、`PlayerViewModel` 的既有接口。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁：333 文件，0 violation / 0 unmarked。
- 单测：361 个用例，360 通过；仅既有 `FolderSyncGuard.test.ets:18` 失败；新增 `online_cover_search_policy` 五条全部通过。
- `List.test.ets` 注册 `OnlineCoverSearchPolicy.test`。

### 设备实测（MatePad Pro 13）

- 示例 OGG `小さな恋のうた`（`cover=0`）自动命中 QQ 封面：
  - `[AudioMeta] online cover search hit: qq 小さな恋のうた`
  - 列表行由默认黑胶封面替换为新封面。
- 其它带真实标题/歌手但无封面的文件（如 `Static Bloom / Lumen Field`）日志为 `online cover search miss`，保持默认封面，文字元数据不受影响。
- FLAC `銀の龍の背に乗って` 已有内嵌封面，未触发联网搜索。
- 证据截图：`.ai/evidence/nas-online-cover-search.png`。

### 已知限制 / 待人工验收

- 第三方源可能命中同名错误封面；策略只保证不把文件名/NAS 路径作为查询词。
- 联网搜索会发送标题/歌手/专辑，不发送音频或路径；仅在无内嵌/系统封面且元数据可信时触发。
- 搜索结果只写在线临时封面，不写曲库/封面来源索引；重启后重新获取。
- 队列串行；大量可见无封面歌曲会持续请求，受 `CoverService` 源限流影响。
- 待人工验收：真实 OGG/FLAC 封面命中与错误匹配、播放页封面同步、下拉刷新不重复搜索、本地歌曲补封面回归。

## 最新修复：NAS Range 元数据改为流式读取（已完成并设备验证）

### 根因与目标

- 原 `HttpRangeReader` 使用 `http.request()` 一次性缓冲；`start=0` 时允许 200 响应。
- 若服务器忽略 Range 并返回 200 + 完整音频，原实现会把整个文件收进内存（42.4MB FLAC 等）。
- 目标：流式接收、限制响应长度、服务器忽略 Range 时尽快中止，不改变正常 206 行为。

### 实现

- 新增 `service/webdav/RangeReadPolicy.ets`：
  - `rangeLength`、`isRangeStatusAccepted`、`exceedsRangeLimit`。
- 重写 `service/webdav/HttpRangeReader.ets`：
  - `http.request()` → `requestInStream()`。
  - `maxLimit` 设为请求区间长度；`dataReceive` 再做 `received + chunk <= expected` 上限检查。
  - 仅接受 206；200 仅允许 `start=0`；`start>0` 的 200 立即 `destroy()`。
  - 超限/超时/异常统一 settle 一次并 `destroy()`，解绑 `dataReceive`/`dataEnd`。
  - 新增 `RANGE_TOTAL_TIMEOUT_MS=20000` 与 `MAX_RANGE_BYTES=16MB` 防御。
  - 保留 Basic Auth、Range 头、连接/读取超时、自签名跳过校验。
- 未修改元数据读取区间：ID3 10B/8MB/64KB、FLAC/OGG 512KB→8MB、OGG 尾部 128KB。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁：334 文件，0 violation / 0 unmarked。
- 单测：364 个用例，363 通过；仅既有 `FolderSyncGuard.test.ets:18` 失败；新增 `range_read_policy` 三条全部通过。
- `List.test.ets` 注册 `RangeReadPolicy.test`。

### 设备实测（MatePad Pro 13）

- 流式 Range 版本下 NAS 目录正常加载：
  - OGG `小さな恋のうた` 仍为 5:24，联网 QQ 封面命中；
  - FLAC `銀の龍の背に乗って` 仍为 6:15，内嵌封面正常；
  - MP3 元数据/封面无回归。
- `range stream` 关键词日志为空，说明当前 NAS 正常返回 206，未触发拒绝/超限。
- 证据截图：`.ai/evidence/nas-streaming-range.png`。

### 已知限制 / 待人工验收

- 当前 NAS 支持 Range，无法在实机直接验证“服务器忽略 Range 返回 200 全文件”的中止行为；已用纯策略单测 + `maxLimit` + 分块上限覆盖。
- `start=0` 且服务器返回 200 小文件（≤请求长度）仍会被接受；这不会产生额外全量流量。
- 若 HTTP 栈不遵守 `maxLimit`，`dataReceive` 分块上限仍会在接收超过 expected 后立即中止。
- 待人工验收：支持/不支持 Range 的 NAS、超大 FLAC/OGG、断网/超时、MP3 ID3 兜底、在线播放回归。

## 最新功能：NAS 文件夹页播放全部（已完成并设备验证）

### 实现

- `pages/index/NasLibraryAdapter.ets` 新增 `audioSongs(songs)`：保持当前顺序，过滤子文件夹。
- `pages/Index.ets`：
  - 新增 `nasPlayableSongs()` / `actionRowPlayAllCount()`。
  - `showPlayAll`：非 NAS 保持显示；NAS 仅在二级页且有音频时显示。
  - `playAllText`：NAS 二级页数量只统计音频，不含文件夹。
  - `onPlayAll`：NAS 根连接列表仍不响应；NAS 二级页转 `playDetailAll()`。
  - `playDetailAll()`：NAS 分支取 `nasPlayableSongs()`，空则提示 `no_songs_title`；否则 `playNasOnline(songs, songs[0].id)` 并 `openPlayer()`。
- 复用现有 `PlayAllHeader`、`playNasOnline`、在线队列/切歌/播放页，不新增资源、权限或 schema。
- `NasLibraryAdapter.test.ets` 新增目录+音频过滤用例。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning）。
- V1/V2、失效层、静默 catch 门禁：334 文件，0 violation / 0 unmarked。
- 单测：365 个用例，364 通过；仅既有 `FolderSyncGuard.test.ets:18` 失败。

### 设备实测（MatePad Pro 13）

- NAS 目录页显示「播放全部 18」，点击后打开播放页并播放第一首。
- 播放列表显示「共 18 首」，顺序与目录列表一致；目录项不进入队列。
- 截图：`.ai/evidence/nas-play-all-action.png`、`.ai/evidence/nas-play-all-queue.png`。
- 当前播放模式为单曲循环，点下一首仍停在当前曲；这是既有播放模式行为，不是 NAS 队列问题。切换顺序/随机后可验证前后切歌。

### 已知限制 / 待人工验收

- 播放全部不额外预取整目录元数据；队列中尚未加载元数据的歌曲仍显示文件名，后续可考虑可见范围外预取。
- 当前示例 NAS 目录没有子文件夹，目录排除主要由 `NasLibraryAdapter` 单测覆盖；搜索后播放全部未实机操作。
- 待人工验收：含子文件夹的目录（数量不含文件夹、播放队列不含文件夹）、搜索后播放全部、顺序/随机模式切歌、NAS 根连接列表不显示播放全部、其他曲库页面回归。

## 最新功能：NAS 页列表末尾「添加连接」（已完成并 Mate 90 Pro 验证）

### 实现

- `components/library/AddPlaylistTile.ets:18`：新增 `label` 参数与 `displayLabel()`，列表/网格共用；歌单页仍在 `PlaylistsView.ets:164` 显式传入「新建歌单」文案。
- `pages/index/components/SongListView.ets:38`：新增 `addTileLabel` / `onAddTile`，在 `LazyForEach` 之后按同一磁贴样式追加末尾入口。
- `pages/index/components/LibraryRootView.ets:45`：Host 新增 `onAddConnection`；仅 NAS 根列表、非搜索、非管理模式传入「添加连接」文案（`:136`）。
- `pages/Index.ets:446`：点击后调用 `webdavImporter.requestAddFormOnOpen()` 并打开 `WEBDAV_IMPORT` 面板。
- `service/webdav/WebDavImportController.ets:120`：打开时消费一次性标记，`startInForm` 为真则 `startAdd()`（`:148`），直接落到新增连接表单；普通 WebDAV 导入仍从连接列表开始。
- `pages/Index.ets:1661`：NAS 根列表可见范围限制在连接数组内，避免末尾磁贴导致 `restoreIndex` 越界。
- 复用现有 `webdav_add_connection` 中英文资源，无新增资源、权限或 schema。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning / suggestion）。
- V1/V2、失效层、静默 catch 门禁：334 文件，0 violation / 0 unmarked。
- 单测：全量通过编译；仅既有 `FolderSyncGuard.test.ets:18` 的 `keeps_partial_scan_below_ratio` 失败，无新增失败。

### 设备实测（Mate 90 Pro，127.0.0.1:5555）

- NAS 根列表末尾显示虚线加号「添加连接」，位于两个连接行之后。
- 点击后底部面板直接显示「添加连接」表单，标题、名称/服务器地址/端口/路径/用户名/密码、地址预览和按钮均正常。
- 表单返回键回到 WebDAV 连接列表（标题「从 WebDAV 导入」），不会关闭整个面板。
- 搜索 `tencent` 时仅显示匹配连接，末尾「添加连接」隐藏；取消搜索后入口恢复。
- 切换网格布局后「添加连接」仍在末尾第三列显示；已恢复列表布局。
- 未实际保存新连接，避免改动现有 NAS 配置；保存后回连接列表并关闭面板刷新 NAS 列表的逻辑沿用现有控制器与 `sheet.active` 监听。
- 截图：`.ai/evidence/nas-add-connection-mate90-root.png`、`.ai/evidence/nas-add-connection-mate90-form.png`、`.ai/evidence/nas-add-connection-mate90-grid.png`。

### 已知限制 / 待人工验收

- 未实机保存新连接；需人工确认保存后关闭面板，NAS 根列表即时出现新连接且可进入目录。
- 未实机检查英文界面、读屏朗读和超长连接名；文案复用既有中英文资源。
- 空连接状态仍走原「导入音乐」空态，不显示末尾磁贴。
- 待人工验收：列表/网格视觉与歌单「新建歌单」一致性、点击反馈、搜索隐藏、保存后刷新、重启后连接持久化。

## 最新功能：NAS 连接列表管理模式（已完成并 Mate 90 Pro 验证）

### 实现

- `pages/index/components/SongListView.ets:58`：新增 `onLongPressGroup` / `onToggleGroup`；NAS 连接行管理态显示复选圈，点击切换选中，长按进入管理。
- `pages/index/components/LibraryRootView.ets:54`：Host 新增长按/切换事件并透传给 `SongListView`。
- `pages/Index.ets:563`：NAS 根列表有连接时在操作行显示管理图标；`manageConnections()`（`:2170`）限定仅 NAS 根列表。
- `pages/Index.ets:478` / `:3632`：长按连接进入管理态并选中该连接；已在管理态时长按切换。
- `pages/Index.ets:2174`：`nasConnectionIds()` 按当前搜索/排序返回可见连接 ID；全选只作用于过滤结果。
- `pages/Index.ets:3609`：批量删除先收集目标连接，再逐个调用 `nasImporter.deleteConnection()`，最后刷新分组与可见状态。
- `pages/Index.ets:706`：管理栏删除按当前模式分流：歌单删除、连接删除、歌曲删除。
- `components/library/ManageBar.ets:23`：新增 `connectionMode`，仅显示「删除」；歌单/连接使用紧凑管理胶囊，NAS 目录仍使用全宽「下载并导入」。
- `pages/index/components/LibraryPageView.ets:311`：NAS 根管理态传入连接模式；NAS 二级页保持下载模式。
- `pages/index/SelectionActionController.ets:179`：新增连接删除确认；复用 `webdav_delete_title` / `webdav_delete_message` / `webdav_delete`。
- 无新增权限、资源或 schema；删除连接保留已导入本地歌曲。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning / suggestion）。
- V1/V2、失效层、静默 catch 门禁：334 文件，0 violation / 0 unmarked。
- 单测：仅既有 `FolderSyncGuard.test.ets:18` 失败，无新增失败。

### 设备实测（Mate 90 Pro，127.0.0.1:5555）

- 长按连接 `192.168.3.14`：进入管理模式，标题显示「已选中 1 项」，该行显示绿色勾选，另一行显示空选圈；末尾「添加连接」隐藏；底部仅显示「删除」。
- 点击第二条 `tencent`：选中数变为 2。
- 管理图标入口：进入管理态时为「已选中 0 项」；顶部全选后选中全部可见连接。
- 搜索 `tencent` 后进入管理并全选：仅 `tencent` 一行被选中，未选中被过滤的 `192.168.3.14`。
- 删除确认框显示「删除连接 / 已导入的歌曲会保留在本地 / 取消 / 删除」；取消不会删除。
- 使用临时连接 `zz-manage-test` 实际执行删除：确认后连接从列表消失，原有两条连接保留，管理态退出，末尾「添加连接」恢复。
- NAS 二级目录管理仍显示「下载并导入」，未出现连接删除。
- 无错误日志。
- 截图：`.ai/evidence/nas-manage-longpress-mate90.png`、`.ai/evidence/nas-manage-select-all-mate90.png`、`.ai/evidence/nas-manage-search-mate90.png`。

### 已知限制 / 待人工验收

- 连接删除不会清理该连接关联的「同步文件夹」记录，与现有设置页删除行为一致，本次未改变该语义。
- 多连接一次性确认删除未实机执行；已验证多选、确认框取消、单连接实际删除，批量删除复用同一逐项删除逻辑。
- 搜索状态下标题区被搜索框占据，选中数量不可见；全选与删除状态仍正常。
- 待人工验收：英文界面/读屏文案、删除后重启确认连接与密码凭据均已清除、同步文件夹残留是否符合预期。

## 最新功能：NAS 标签按连接数显隐、单连接直达（已完成并设备验证）

### 实现

- `pages/index/LibraryTabs.ets:32`：新增 `visibleTabOrder()`、`normalizeVisibleTabOrder()`、`mergeHiddenTabOrder()`。
- `pages/Index.ets:210`：新增 `fullTabOrder` 保存完整标签顺序；`state.tabOrder` 只保存当前可见顺序。
- `pages/Index.ets:1053`：启动时加载完整顺序、按连接数派生可见顺序，再决定首个标签。
- `pages/Index.ets:2691`：NAS 无连接时从可见标签移除；连接恢复时按完整顺序插回原位置。
- `pages/Index.ets:2790`：持久化完整顺序；NAS 隐藏期间重排其他标签时用 `mergeHiddenTabOrder()` 保留 NAS 相对位置。
- `pages/Index.ets:2756`：唯一连接时 `maybeEnterSoleNasConnection()` 直接打开该连接；启动、切换 NAS、连接数变为 1 都会触发。
- `pages/Index.ets:2768`：`isSoleNasDetail()` / `isSoleNasConnectionRoot()` 定义单连接直达页与根目录。
- `pages/Index.ets:2271`：唯一连接根目录标题固定为「NAS」。
- `pages/Index.ets:1279`：唯一连接根目录系统返回 `false`，交由系统退出应用；页头返回通过 `terminateSelf()` 退出。
- `components/library/LibraryHeader.ets:24`：新增 `showDetailBack` / `showSettingsInDetail`；唯一连接直达页隐藏返回箭头，并显示设置齿轮。
- `pages/Index.ets:1583`、`:2650`、`:3045`、`:3425`、`:3784`：设置关闭、WebDAV 面板关闭、NAS 根刷新、连接删除后统一刷新标签显隐。
- `pages/Index.ets:3761`：批量删除期间用 `nasConnectionsChanging` 抑制中间连接数触发自动进入。
- 无新增资源、权限、schema 或持久化格式；复用 `tab_nas` 资源作为标题。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL；清理后完整重建也通过。
- `devecocli check lint --incremental`：0 error（仅既有 warning / suggestion）。
- V1/V2、失效层、静默 catch 门禁：334 文件，0 violation / 0 unmarked。
- 单测：仅既有 `FolderSyncGuard.test.ets:18` 失败；新增 `library_tabs` 可见性/合并用例通过。
- 曾出现 `@Monitor('vm.nasImporter.connections')` 不生效的编译警告，已改为在连接变更入口显式调用 `refreshNasTabsAfterConnectionsChanged()`。

### 设备实测

- MatePad Pro 13（唯一连接）：点击 NAS 标签直接进入唯一连接目录，不显示连接根列表。
- 唯一连接直达页标题显示「NAS」，左上无返回箭头；右上显示搜索、布局、齿轮设置三个图标。
- 点击齿轮设置可正常打开设置面板。
- Mate 90 Pro（两个连接）：NAS 标签保留，点击后仍显示连接根列表。
- Mate 90 Pro 通过管理态删除到只剩 1 个连接后，自动进入剩余连接。
- 测试后 MatePad Pro 已恢复为唯一连接状态；临时新增/删除的连接已清理。
- 截图：`.ai/evidence/nas-single-direct-settings-icon-tablet-v2.png`。

### 已知限制 / 待人工验收

- 0 个连接的标签隐藏未在真实设备上操作验证（会删除现有真实连接）；已由 `LibraryTabs` 纯函数单测覆盖，需人工在空连接环境确认标签栏与 Tabs 均无 NAS。
- 唯一连接根目录的系统返回退出与页头返回 `terminateSelf()` 未实际触发验证；页头返回按钮已在根目录隐藏。
- 唯一连接进入子文件夹后会恢复文件夹标题和返回箭头；只有连接根目录隐藏返回。
- 隐藏期间拖拽标签后的 NAS 位置恢复已由单测覆盖，未做设备拖拽验证。
- 待人工验收：0 连接隐藏、系统返回退出、唯一连接子目录返回、NAS 隐藏期间重排、英文界面。

## 最新功能：NAS 连接管理精简、WebDAV 同步移除（已完成并设备验证）

### 实现

- 中英文 `nas_management`：NAS管理 → NAS连接管理 / NAS connection management。
- 中英文 `import_from_webdav`、`webdav_title`：从 WebDAV 导入 → 新增 WebDAV 连接 / Add WebDAV connection。
- `WebDavContentView.ets`：只保留连接列表与新增/编辑表单，删除 BROWSE 分支。
- `WebDavConnectionListView.ets`：删除同步文件夹区块；连接行点击改为编辑；保留编辑/删除按钮与添加连接。
- `SettingsNasSheet`/`SettingsPage`/`SheetHostView`/`WebDavImportSheet`：删除 `sync` 参数和 BROWSE 标题分支。
- 删除 `WebDavBrowserView.ets`（WebDAV 面板目录浏览）。
- 删除 WebDAV 同步功能：
  - `model/WebDavSyncFolder.ets`
  - `service/webdav/WebDavSyncFolderStore.ets`
  - `service/webdav/WebDavFolderScanner.ets`
  - `service/webdav/WebDavFolderSyncController.ets`
  - `entry/src/test/WebDavSyncFolder.test.ets`
- `PlayerViewModel.ets`：删除 `webdavSync` 字段/初始化/自动同步调用；本地 `MusicFolderSyncController` 保持。
- 删除 `webdav_sync_*` 与 `webdav_importing` 中英文资源；保留 NAS 标签下载导入所需资源。
- `docs/webdav-import.md` 更新为连接管理 + NAS 播放说明，明确同步功能已移除。
- 历史 `nightsea_webdav_sync` 配置不再读取；已导入歌曲保留。
- 本地音乐文件夹同步（导入菜单「同步文件夹」、设置页音乐文件夹）未改动。

### 自动验证

- `devecocli build`：清理后完整重建 BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning / suggestion）。
- V1/V2、失效层、静默 catch 门禁：329 文件，0 violation / 0 unmarked。
- 单测：仅既有 `FolderSyncGuard.test.ets:18` 失败；`WebDavSyncFolder` 测试已随功能删除。

### 设备实测（MatePad Pro 13）

- 设置 → 存储：入口显示「NAS连接管理」。
- 打开 NAS连接管理：标题正确；只有连接列表、添加连接、编辑/删除；无同步文件夹区块。
- 点击连接行：进入「编辑连接」表单，不进入目录、不触发下载。
- 导入音乐：「同步文件夹」仍存在（本地音乐文件夹同步）；WebDAV 行显示「新增 WebDAV 连接」。
- 打开「新增 WebDAV 连接」：面板标题一致，仅显示连接列表/添加连接，无目录浏览。
- NAS 标签页：仍可直接进入唯一连接目录，标题「NAS」，播放全部 18 等在线能力正常。
- 截图：`.ai/evidence/nas-connection-management-tablet.png`。
- 未发现应用层错误日志；系统级 AVMetadata/PixelMap 日志为既有噪声。

### 已知限制 / 待人工验收

- 设置页/全局 WebDAV 面板不再提供目录浏览；下载导入入口仅保留在 NAS 标签页。
- 历史 WebDAV 同步配置未清理，只是不再读取；如需彻底清空旧 Preferences 需另行确认。
- 未实机验证英文界面、旧同步配置存在时的启动行为、NAS 标签下载导入回归。
- 待人工验收：英文文案、本地文件夹同步回归、NAS 在线播放/下载导入回归、旧配置残留是否符合预期。

## 最新功能：NAS 歌曲更多菜单（已完成并设备验证）

### 实现

- `SongRow`/`SongCard`/`SongEntryView` 新增 `showFavorite`；NAS 音频只显示更多，不显示收藏。
- `CategoryDetailView` 的 `showActions` 叠加 `isSongSelectable(song)`，NAS 文件夹行不显示更多；`LibraryPageView` 对 NAS 关闭收藏。
- `Index.detailRowActions` 对 NAS 恢复为 true；`Index` 新增 `downloadNasSong()`，并把批量/单曲下载收敛到 `downloadNasEntries(entries, exitManage)`。
- `SongActionSheet` 新增 `onlineOnly` 分支：仅显示「下载并导入」与「歌曲信息」；本地菜单和在线歌词菜单不变。
- `SongActionController` 新增 `downloadOnlineImport()`；`SongActionHost` 新增 `downloadOnlineSong`，由 Index 绑定。
- `SongInfoSheet` 新增在线分支，展示文件名、格式、时长、大小、平均码率、连接名和远端路径；跳过本地文件/歌词/响度/封面来源读取。
- 新增中英文 `info_connection`、`info_remote_path`。
- `SheetHostView` 传入在线标记与连接名；`infoSongConnectionName()` 按 `remoteConnectionId` 查询。
- 顺带修复 `SongInfoSheet.retryCover()` 的既有 `await-thenable` lint error：先把 `onRefreshCover()` 结果声明为 `Promise<boolean>` 再 await。
- `docs/webdav-import.md` 补充 NAS 更多菜单约定。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 单测：仅既有 `FolderSyncGuard.test.ets:18` 失败，无新增失败。
- 门禁：失效层 329 文件 0 violation；V1/V2 329 文件 0 violation；静默 catch 88 empty/88 marked/0 unmarked；schema 7 表 aligned。

### 设备实测（MatePad Pro 13）

- NAS 列表：音频行右侧只有更多，无收藏；点击更多显示「下载并导入」「歌曲信息」。
- NAS 网格：音频卡片右上角更多可打开同一菜单；无收藏。
- 在线歌曲信息：显示文件名、格式、大小、连接、远端路径；返回可回到更多菜单；无本地采样率/播放次数/增益/歌词/封面来源。
- 单曲「下载并导入」：菜单关闭，文件下载并出现在本地歌曲搜索「Glass Harbor」中。
- NAS 管理模式：长按进入选择态，行尾更多消失，显示勾选框，批量「下载并导入」入口仍在。
- 本地回归：本地歌曲行仍显示收藏+更多；本地菜单仍含下一首/队列/歌单/分享/另存为/歌曲信息；本地歌曲信息仍显示采样率/播放次数/增益/歌词/封面来源/文件路径。
- 证据：`.ai/evidence/nas-song-more-list.png`、`nas-song-more-menu.png`、`nas-song-info-online.png`、`nas-song-more-grid.png`、`nas-song-more-download-imported.png`、`nas-song-more-local-regression.png`。

### 已知限制 / 待人工验收

- 在线歌曲只提供下载与信息，不提供队列/收藏/歌单/分享/删除，与当前在线播放能力裁剪一致。
- 在线时长/码率依赖远端元数据是否已解析；未解析时显示「未知」。
- 待人工验收：英文文案、更多菜单在文件夹行确实隐藏、在线信息返回层级、下载重复文件提示。

## 最新调整：管理模式页头返回按钮与 NAS 下载栏收窄（已完成并设备验证）

### 实现

- `LibraryConstants.ets` 新增 `MANAGE_DOWNLOAD_PILL_WIDTH = 168`，覆盖英文 `Download and import`。
- `ManageBar`：`downloadMode` 使用紧凑胶囊宽度；歌单/连接管理保持 112，普通管理模式保持全宽。高度、底部间距和玻璃效果不变。
- `LibraryHeader`：
  - 管理态优先显示标题与返回，不再被搜索栏遮挡；退出后搜索状态保留。
  - 管理标题左侧显示返回按钮，点击调用 `onExitManage()`。
  - 详情页管理态返回只退出管理；普通详情页返回逻辑不变。
- 事件链路：`Index.buildHeaderHost()` → `LibraryFloatingHeaderView` → `LibraryHeaderView` → `LibraryHeader`，最终调用 `Index.exitManage()`，保留 `restoreManageScroll()`。
- `LibraryHeaderView` 不再直接绑定 `selection.exit()`，避免丢失滚动位置恢复。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 单测：仅既有 `FolderSyncGuard.test.ets:18` 失败。
- 门禁：失效层 329 文件 0 violation；V1/V2 0 violation；静默 catch 88 empty/88 marked/0 unmarked；schema 7 表 aligned。

### 设备实测

- 平板（2880×1920）：
  - 歌曲页管理态：左上角返回按钮出现，点击退出管理。
  - 歌单页管理态：返回按钮出现，点击退出管理。
  - 文件夹详情管理态：返回只退出管理，仍停留在详情页（「播放全部 55」未消失）。
  - NAS 歌曲管理态：底部下载背景由整条收窄为 168vp 紧凑胶囊；返回可退出管理。
- 手机（1280×2832，2 个 NAS 连接）：
  - NAS 连接管理态：左上角返回按钮出现；底部删除胶囊宽度保持 112vp；点击返回退出管理。
- 未发现应用层异常日志。
- 证据：`.ai/evidence/manage-back-songs-tablet.png`、`.ai/evidence/manage-nas-download-compact-tablet.png`、`.ai/evidence/manage-back-nas-connections-phone.png`。

### 已知限制 / 待人工验收

- 英文界面下 `Download and import` 是否在 168vp 胶囊内完整显示，需人工切换英文确认。
- 歌单/连接管理仍使用 112vp；仅 NAS 单一下载操作使用 168vp。
- 待人工验收：英文宽度、搜索打开后进入管理时标题/返回的过渡、退出管理后的滚动位置恢复。

## 最新调整：播放全部不可用时置灰（已完成并设备验证）

### 实现

- `PlayCircle` 新增 `dimmed`：灰色圆底 + 灰色播放图标，并在读屏中朗读“不可用”。
- `PlayAllHeader` 新增 `playAllDisabled`：保留播放全部区域，禁用点击；标题文字同步变灰。
- `LibraryActionRowHost` 增加 `playAllDisabled`，由 `Index` 计算：
  - NAS 根连接列表：可播放数量为 0，显示「播放全部」灰色且无数量。
  - NAS 空目录或加载中：显示「播放全部 0」灰色。
  - 任意标签页可播放数量为 0：统一置灰（歌单空页等）。
  - 数量大于 0：保持绿色可点击。
- NAS 根页仍显示播放全部区域，不再用 `Blank` 留空。
- `actionRowPlayAllCount()` 对 NAS 根列表防御性返回 0。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 单测：仅既有 `FolderSyncGuard.test.ets:18` 失败。
- 门禁：失效层 329 文件 0 violation；V1/V2 0 violation；静默 catch 88 empty/88 marked/0 unmarked；schema 7 表 aligned。

### 设备实测

- 手机（2 个 NAS 连接）：NAS 根页显示灰色「播放全部」，点击无反应；排序/管理仍可用。
- 手机歌单页：「播放全部 0」置灰，点击无反应。
- 平板单连接 NAS 目录：「播放全部 18」保持绿色可点击。
- 证据：`.ai/evidence/nas-root-play-all-disabled-phone.png`、`.ai/evidence/play-all-zero-disabled-phone.png`、`.ai/evidence/play-all-positive-nas-tablet.png`。

### 已知限制 / 待人工验收

- 目录连接/列目录期间播放全部短暂显示灰色 0，加载完成后恢复。
- 待人工验收：读屏禁用状态、深色/浅色主题下灰色对比度、英文界面文案。

## 最新调整：NAS 下载封面进度与 FIFO 下载队列

### 实现

- 新增通用 `RingProgress`，迷你播放器 `MiniProgressRing` 复用同一环形进度样式。
- 新增 `CoverDownloadRing`：当前下载歌曲封面显示环形进度；排队歌曲显示空环 + download 图标。
- `WebDavImportController`：
  - 记录 `currentEntryPath`，提供 `downloadProgressForSong(song)`。
  - 增加 `queuedPaths`、`queuedEntries`、`queueDraining` 与 FIFO `runDownloadQueue()`。
  - 当前下载中再次点击「下载并导入」会入队并 toast `webdav_download_queued`，当前批次完成后自动继续。
  - `isSongQueued(song)` 用于封面排队状态。
  - 取消当前下载/离开时清空未开始队列。
- `SongRow`/`SongCard`/`SongEntryView`/`CategoryDetailView` 接入 `nasDownloadProgress` 与 `nasDownloadQueued`。
- 新增中英文「已加入下载队列 / Added to download queue」。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error。
- 设备截图已保存：`.ai/evidence/nas-download-progress-ring.png`、`.ai/evidence/nas-download-queue-tablet.png`。
- 受测试 NAS 下载速度较快影响，未稳定捕捉到连续排队瞬间；队列自动续跑需人工用较大文件或慢速网络验收。

### 已知限制 / 待人工验收

- 排队为内存 FIFO，应用重启不恢复；同一时间只下载一个文件。
- 待人工验收：大批量/慢速网络下的排队标记、自动续跑、取消清空队列、云音频下载遮罩回归。

## 最新调整：下载/导入封面遮罩与 loading

### 实现

- `CoverDownloadRing` 增加 `coverRadius`、`importing`：
  - 非排队时显示封面遮罩 `Theme.MASK_52` + 中心 `LoadingProgress` + 环形进度；
  - `importing` 时环形显示满进度；
  - 排队时仍只显示空环 + download 图标。
- `WebDavImportController` 新增 `importingPaths`：
  - 下载成功条目路径在进入 `IMPORTING` 前写入；
  - `isSongImporting(song)` 精确匹配连接 + sourcePath；
  - finally/clearProgress 清理，避免遮罩残留。
- `CategoryDetailView`/`SongEntryView`/`SongRow`/`SongCard` 接入 `nasDownloadImporting`。
- 状态优先级：下载进度 > 导入中 > 排队 > 云端下载。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error。
- 设备截图 `nas-download-mask-loading-2.png` 未捕捉到遮罩，因测试文件可能已导入或被快速跳过；真实慢速下载/导入仍需人工确认。

### 待人工验收

- 慢速网络下下载遮罩/loading/圆环是否同时出现。
- 导入阶段是否在整批歌曲封面上显示遮罩+满进度环。
- 排队歌曲是否保持空环+download 图标且无遮罩。

## 最新调整：点击下载中歌曲确认取消

### 实现

- `CategoryDetailView`：非管理态点击正在下载的歌曲时弹 `AlertDialog`，不再直接播放；「继续下载」关闭弹窗，「取消下载」红色按钮调用 `cancelDownload()`。
- 新增中英文 `webdav_cancel_download_message`、`webdav_continue_download`。
- `WebDavImportController.cancelDownload()`：只设置当前取消标记，不再清空队列。
- 新增 `cancelCurrentOnly`、`cancelledAt`：
  - 当前取消后，将同一批次未开始的条目插回队列最前面；
  - 已下载完成、尚未导入的 sources 仍导入；
  - 外部队列保留，导入后继续下一首。
- `runDownloadQueue()` 不再因当前取消清空队列；全局 `cancel()` 仍清空队列。
- 取消中/排队/导入中/管理态点击行为保持原样。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error。
- 未做设备确认（下载文件较小，排队/取消窗口难以稳定命中）。

### 待人工验收

- 下载中点击歌曲是否弹确认框且不播放。
- 确认取消后当前封面的圆环/遮罩消失，下一首自动开始。
- 取消框「继续下载」是否保持任务。
- 批量下载中取消当前，已完成文件是否正常导入、未开始条目是否继续。

## 最新调整：SongCard 下载进度环内缩

- `CoverDownloadRing` 新增 `ringSize`、`ringStrokeWidth`；0 时保持原 `coverDimension + 4` / 2vp。
- `SongCard` 新增 `downloadRingSize() = max(40, coverSize - 16)`，下载/导入/排队三态传 `ringSize` 与 3vp 线宽。
- 列表行继续使用默认外圈小环，迷你播放器不受影响。
- build：SUCCESSFUL；lint：0 error。
- 设备视觉确认未捕捉到下载状态（测试文件下载过快），需人工/慢速网络确认内缩环与 loading 间距。

## 最新调整：SongCard 进度环增粗、完成反馈与节流

### 实现
- `CoverDownloadRing` 新增 `completed`、`loadingColor`、`ringTrackColor`：完成态显示遮罩 + 满环 + check，不显示 loading。
- `SongCard` 进度环线宽 3vp → 4vp，`ringSize` 不变；loading 改白色 `Theme.TEXT_1`，轨道改 `Theme.WHITE_08`；`SongRow` 保持 2vp 与默认颜色。
- `WebDavImportController` 新增 `completedPaths` 与 1200ms 计时器；仅在 `importSources()` 返回 `started === true` 后标记完成；`isSongCompleted()` 接入 `SongRow`/`SongCard`；取消当前或导入未启动不显示 check。
- 下载进度 UI 更新合并到 200ms 一次，最终 100% 立即更新，降低 NAS 列表重绘频率。

### 自动验证
- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error。

### 待人工验收
- 网格卡片圆环加粗但外径不变，loading 白色、轨道更淡。
- 下载+导入完成后行/卡片短暂显示满环 + check，约 1.2s 后消失。
- 取消当前或导入未启动时不应出现 check；慢速下载下进度更新仍平滑。

## 最新修复：NAS 连接失败闪现二级页

### 根因与修复
- 根因：`Index.openNasConnection()` 在发起连接前写入 `selectedGroupKeys`，详情页立即挂载；连接失败后清理该 key，造成二级页闪现。
- `WebDavImportController.loadPath()` 改为返回 `boolean`；`connectAndBrowse()` 仅在 `client.connect()` 与根目录 `/` 列表都成功后设置 `view = BROWSE`，首次列表失败会关闭 client 并清空 active 连接状态。
- `Index.openNasConnection()` 增加 `nasOpening` 防重复与 `nasOpenToken` 丢弃旧请求；`selectedGroupKeys`、排序默认值、字母、可见范围、滚动复位、元数据重置与搜索清空全部延后到连接成功后执行。
- 失败或切换标签页时保持/回到 NAS 连接列表，不再挂载详情页；原「连接失败」Toast 保留。

### 自动验证
- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error。

### 待人工验收
- 点击不可达的 NAS 连接：停留在连接列表，仅出现连接失败 Toast，无二级页闪现。
- 点击正常连接：根目录加载完成后直接进入详情页，排序/滚动状态正常；连接进行中重复点击不会叠加请求。

## 最新调整：NAS 完成 check 加粗与进度环进出动画

### 实现
- `Theme` 新增 `ICON_STROKE_HEAVY = 2.2`，高于 `Icon` 的 Bold 阈值 2.1，用于完成 check；原 `ICON_STROKE_BOLD = 2.0` 实际只会渲染为 Medium。
- `CoverDownloadRing`：
  - 完成 check 使用 `ICON_STROKE_HEAVY`。
  - 环首次挂载时从 `0.88` 缩放淡入到 `1`（220ms）。
  - check 出现使用 0.6 → 1 缩放 + 透明过渡（200ms），消失使用 1 → 0.84（140ms）。
  - loading 与遮罩在下载/导入切换时加入短透明度过渡。
- `SongRow`/`SongCard` 将进度、导入、排队、完成四段 `CoverDownloadRing` 分支合并为一个覆盖层：
  - 新增 `hasNasDownloadOverlay()`、`nasOverlayProgress()`、`nasOverlayQueued()`、`nasOverlayCompleted()`。
  - 覆盖层出现 200ms 淡入、消失 160ms 淡出；不再因状态切换重复创建多个环。
- 队列不等待动画：`markCompleted()` 的 1.2s 计时器不会阻塞 `runDownloadQueue()`；下一首在当前批次下载+导入结束后立即开始。

### 自动验证
- `devecocli check arkts`：No errors found in 4 file(s)。
- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error。

### 待人工验收
- 行/卡片模式：check 明显加粗；环出现时有轻微缩放淡入，完成结束时整体淡出，无硬切。
- 下载 → 导入 → 完成期间只有一个环，无双环闪烁。
- 取消/失败只淡出，不出现 check。
- 队列连续下载：上一首 check 动画期间，下一首应已开始下载（当前实现下一首在当前批次导入结束后开始）。

## 版本号更新

- `AppScope/app.json5`：`versionCode` 1000020 → 1000021。
- `versionName` 保持 1.5.0，`buildVersion` 保持 "1"。
- `devecocli build`：BUILD SUCCESSFUL。

## 最新修复：NAS 在线歌曲隐藏云同步角标

- `CloudLibraryController.cloudSyncBadgeState()` 入口对 `song.onlineOnly` 返回 `HIDDEN`，NAS 在线条目不再参与 `SongKey`/云文件集合匹配。
- 下载导入后的 NAS 歌曲 `onlineOnly=false`，继续显示真实云同步状态。
- `devecocli check arkts`：No errors found。
- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error。

## 最新调整：WebDAV 连接名称改为内联输入

- `WebDavConnectionFormView` 的“名称”字段从上方标签 + 胶囊输入框改为 `GroupedField` 行内输入：左侧标签、右侧透明输入框、独立卡片容器。
- 删除旧 `TextField`/`FieldLabel` builder；新增/编辑连接共用新样式。
- `devecocli check arkts`：No errors found。
- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error。

## 最新调整：自签名证书启用确认提示

- `WebDavConnectionFormView` 在开启“允许自签名证书”时弹出 `AlertDialog`，说明关闭证书校验的安全风险及自签名证书下 NAS 在线播放不可用。
- 取消、点遮罩、返回键或 ESC 关闭都会回滚开关；只有“仍然启用”才保留开启。
- 新增中英文 `webdav_self_signed_title`、`webdav_self_signed_message`、`webdav_self_signed_enable`。
- 已有自签名连接打开编辑页不重复弹窗；HTTP 切换仍强制关闭自签名。
- 自签名与 HTTP 开关拆成无参 Builder，Toggle 直接读取 `allowSelfSigned`/`useTls`，修复取消后状态已回滚但开关视觉残留的问题。
- `devecocli check arkts`：No errors found。
- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error。

## 最新调整：NAS 直接添加连接半模态返回退出

- `WebDavImportController` 增加 `formAsRoot`：仅 NAS 标签页“添加连接”直接打开表单时为 true。
- 该状态下 `handleBack()` 返回 false；`WebDavImportSheet` 头部返回检测到 false 后调用 `onClose()`，系统返回也由 SheetSession 直接关闭面板。
- 从连接列表进入新增/编辑时 `formAsRoot=false`，返回仍回到连接列表。
- 保存成功、编辑、`cancel()`、重新 `open()` 都会清除该状态。
- `WebDavContentView` 通过 `controller.isFormRoot()` 判断：直接添加时 FORM 使用 `TransitionEffect.IDENTITY`，不再右向左滑入；列表新增/编辑仍保留原推入动画。
- `devecocli check arkts`：No errors found。
- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error。

## 最新调整：播放全部不再进入播放页

- `Index.playDetailAll()` 删除 NAS 与本地二级页的两处 `openPlayer()`；播放全部只设置队列并开始播放，停留当前页。
- NAS 在线播放失败仍 Toast，空列表仍 Toast；根级列表原本就不跳转。
- 单击歌曲、接续播放 `playerOpenSeq` 等入口不变。
- `devecocli check arkts`：No errors found。
- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error。

## 最新修复：NAS 在线播放页显示更多菜单

### 实现

- `PlayerMenu.ets`：新增 `onlineOnly` 与 `onDownloadImport`；在线模式只渲染「下载并导入」和「歌曲信息」，本地模式保持加入歌单/分享/上传/信息不变。
- `PlayerTopBar.ets`：新增 `onlineOnly` 参数与 `onMenuDownloadImport` 事件，`PlayerMenuBuilder` 透传；更新注释，在线时菜单按钮不再隐藏。
- `Index.ets`：顶部栏 `showMenu` 改为 `hasCurrent()`，传入 `onlineOnly: this.vm.isOnlinePlayback()`；新增 `downloadPlayerMenuOnlineSong()` 与 `openPlayerMenuOnlineInfo()`；`onMenuInfo` 按在线/本地方向分派。
- `docs/webdav-import.md`：补充播放页/歌词页「更多」只提供下载导入与歌曲信息的约定与手工验证项。

### 自动验证

- `devecocli check arkts`：当前 CLI 不支持（`unknown command 'arkts'`），改用 build/lint。
- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- V1/V2 334 文件 0 violation；失效层 334 文件 0 violation；静默 catch 88 empty / 88 marked / 0 unmarked。
- 未新增单测：本次只做 UI 参数接线，无新增纯业务逻辑。

### 已知限制 / 待人工验收

- 下载并导入依赖 NAS 浏览会话（`nasAdapter.entryForSong` + 活动 WebDAV client）；若先退出 NAS 目录再进播放页，条目缓存已释放，会走既有 `webdav_import_failed` 提示。
- 待人工验收：NAS 在线播放页右上角出现更多；菜单仅两项；歌曲信息可开关；下载导入可执行并出现在本地曲库；歌词页同样可见；切到本地歌曲后菜单恢复本地项。

## 最新修复：NAS 在线队尾下一首、切歌歌词与清空队列

### 实现

- `PlayerViewModel.nextOnline()`：队尾只返回 `false`，不再修改 `isPlaying` / `positionMs`；`next()` 手动入口在返回 false 时 Toast（队列为空提示 `queue_empty`，否则 `queue_last_song`），当前歌曲继续播放；`handleCompleted()` 自然播完队尾时仍设为暂停并落到末尾。
- `nextOnline()` / `previousOnline()` / `playOnlineIndex()`：切歌后由 `lyrics.resetState(false)` 改为 `void lyrics.loadLyrics(target, false)`，优先应用 `OnlineLyricsMemory` 缓存，无缓存时自动检索三源。
- 新增 `clearOnlineQueueByUser()`：清空在线队列并推进 `onlineQueueVersion`；当前歌曲继续播放。
- `QueueSheet`：`queueCount()` 增加 `onlineQueueVersion` 依赖；“清空”按钮对本地与在线都显示，在线不显示保存到歌单。
- `SheetHostView.onClear`：在线走 `clearOnlineQueueByUser()`，本地仍走 `clearPlayQueueByUser()`。
- 中英文新增 `queue_last_song`（已经是最后一首 / Already on the last song）。
- `OnlinePlayback.test.ets` 新增 `clears_online_queue_and_stops_navigation`。
- `docs/webdav-import.md` 补充在线队列清空、切歌歌词与队尾提示约定。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion；`QueueSheet` 复用组件/缓存数量提示为既有性能提示）。
- V1/V2：334 文件 0 violation；失效层：334 文件 0 violation；静默 catch：88 empty / 88 marked / 0 unmarked。
- 单测：`hvigorw ... test` 执行成功；新增 `clears_online_queue_and_stops_navigation` 无失败输出；仅既有 `FolderSyncGuard.test.ets:18` 的 `keeps_partial_scan_below_ratio` 失败。
- `devecocli check arkts`：当前 CLI 不支持（unknown command），已用 build/lint 覆盖。

### 待人工验收

- 最后一首点“下一首”：Toast「已经是最后一首」，当前歌曲继续播放，图标/进度正常。
- 自然播完最后一首：停在末尾，无提示。
- 在线切歌：缓存歌词立即显示；无缓存自动检索；切回已播歌曲立即恢复歌词。
- 队列面板清空：列表变空、当前歌曲继续播放；再点下一首提示播放列表为空。
- 本地播放队列清空、保存到歌单、单行移除等行为无回归。

## 最新修复：NAS 在线播放“上一首”对齐本地

### 实现

- `PlaybackNavigator.ets`：`PREVIOUS_RESTART_THRESHOLD_MS` 改为导出常量，供在线 `previous()` 复用。
- `PlayerViewModel.previous()` 在线分支：`positionMs > 10 秒` 时 `seekTo(0)` 回到本曲开头；否则调用 `previousOnline()`，返回 false 时按队列是否为空 Toast `queue_empty` / `queue_first_song`。
- `previousOnline()` 改为返回 `boolean`：无上一首返回 false；成功切歌返回 true。Mini 播放器/滑动使用的 `previousTrack()` 仍直接调用并保持强制切歌，不做 10 秒判断。
- 中英文新增 `queue_first_song`（已经是第一首 / Already on the first song）。
- `OnlinePlayback.test.ets` 清空用例补充 `previous()` 返回 undefined 断言。
- `docs/webdav-import.md` 补充上一首行为约定与手工验证项。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- V1/V2：334 文件 0 violation；失效层：334 文件 0 violation；静默 catch：88 empty / 88 marked / 0 unmarked。
- 单测：`hvigorw ... test` 执行成功；`online_playback` 全部用例无失败输出；仅既有 `FolderSyncGuard.test.ets:18` 的 `keeps_partial_scan_below_ratio` 失败。
- `devecocli check arkts`：当前 CLI 不支持（unknown command），已用 build/lint 覆盖。

### 待人工验收

- 在线播放超过 10 秒点“上一首”：回到本曲开头，不切歌、无 Toast。
- 不足 10 秒点“上一首”：切上一首，进度归零，歌词按缓存/三源加载。
- 第一首点“上一首”：Toast「已经是第一首」，当前播放不中断。
- 清空在线队列后点“上一首”：Toast「播放列表为空」。
- Mini 播放器上一首/滑动切歌仍强制切歌；本地歌曲上一首行为无回归。

## 最新功能：NAS 在线播放队列支持单曲移除

### 实现

- `OnlinePlaybackQueue.ets`：新增 `detachedCurrent` / `detachedAt`，允许删除当前曲后继续播放并从删除位置导航；`remove(songId)` 使用新数组替换 `songs`，确保队列面板数据源刷新。
- `current()` 在 detached 时返回被移除但仍在播放的歌曲；`all()/count()` 只包含列表内歌曲；`next/previous/peek` 在 detached 时按删除位置取前/后一首；`setIndex/setSongs/clear` 清理 detached。
- `randomOther()` 改为直接基于剩余数组选曲，避免 detached 时返回被移除的歌曲。
- `PlayerViewModel.removeFromQueue()` 在线分支调用 `onlineQueue.remove()` 并推进 `onlineQueueVersion`。
- `QueueSheet` 在线行改为 `showAction: true`，复用现有 X 图标与 `remove_from_queue` 文案。
- `OnlinePlayback.test.ets` 新增删除非当前曲、删除当前曲、单曲循环删除当前曲、删除唯一当前曲、未知 id 等用例。
- `docs/webdav-import.md` 补充单曲移除语义与手工验证项。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- V1/V2：334 文件 0 violation；失效层：334 文件 0 violation；静默 catch：88 empty / 88 marked / 0 unmarked。
- 单测：`hvigorw ... test` 执行成功；`online_playback` 删除相关用例无失败输出；仅既有 `FolderSyncGuard.test.ets:18` 的 `keeps_partial_scan_below_ratio` 失败。
- `devecocli check arkts`：当前 CLI 不支持（unknown command），已用 build/lint 覆盖。

### 待人工验收

- NAS 在线播放打开播放队列：每行右侧显示 X 删除按钮，包括当前播放行。
- 删除非当前歌曲：该行消失，当前歌曲继续播放，计数减少，上一首/下一首顺序正确。
- 删除当前歌曲：该行消失但声音继续；再点上一首/下一首按删除位置继续。
- 删除到列表为空：显示空态，当前歌曲继续；上一首/下一首 Toast「播放列表为空」。
- 删除后再点列表其他歌曲可正常切换；本地队列删除/清空/保存到歌单无回归。

## 最新调整：NAS 下拉刷新保持列表并显示加载图标

### 实现

- `Index.detailLoading`：NAS 的 CONNECTING/LISTING 阶段增加 `!state.listRefreshing` 条件，下拉刷新时不再切换到整页 LoadingProgress，保留已有 GridSurface 与列表。
- `GridSurface.ets`：新增 `showRefreshIndicator`；为 true 时 `RefreshHint` 显示 44vp 高的顶部 LoadingProgress（20vp、Theme.ACCENT），默认 false 仍为 0 高度隐藏刷新头。
- `LibraryRootGrid.ets`：新增同名参数并透传给 GridSurface。
- `SongListView.ets`：NAS 根列表传入 `showRefreshIndicator: this.mode === LibraryView.NAS`，覆盖列表/网格布局。
- `CategoryDetailView.ets`：NAS 目录详情传入 `showRefreshIndicator: this.mode === LibraryView.NAS`。
- `docs/webdav-import.md` 补充下拉刷新行为与手工验证项。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- V1/V2：334 文件 0 violation；失效层：334 文件 0 violation；静默 catch：88 empty / 88 marked / 0 unmarked。
- 本次仅 UI 可见性调整，未新增单测；单测执行成功，仅既有 `FolderSyncGuard.test.ets:18` 失败。
- `devecocli check arkts`：当前 CLI 不支持（unknown command），已用 build/lint 覆盖。

### 待人工验收

- NAS 目录详情下拉刷新：列表保持可见，顶部出现加载图标；刷新后内容更新，图标收起。
- NAS 根连接列表下拉刷新：连接列表保持可见，顶部出现加载图标。
- 断网/服务器错误时刷新：旧列表保留，仅错误 Toast，无整页空白。
- 列表为空时不提供下拉刷新，维持现有空态行为。
- 首次进入 NAS 连接/目录仍显示整页加载态；其他标签页下拉刷新无新增图标。

## 最新功能：NAS 连接中 loading 与切换连接取消

### 实现

- `WebDavClient.ets`：新增 `activeRequest` / `closed`；`propfind()` 在关闭后抛 `CANCELLED`，并在 `finally` 安全销毁请求；`close()` 真正 `destroy()` 在途 HttpRequest。
- `WebDavImportController.ets`：
  - 新增 `@Trace connectingConnectionId`、`connectSession`、`connectClient` 与 `closeConnectClient()`。
  - `connectAndBrowse()` 每次尝试递增 connectSession；开始时关闭旧 connecting/active client；连接、首次 `loadPath('/')` 返回后均校验令牌，过期静默退出；当前失败才 Toast。
  - `loadPath()` 同时校验 `session` 与 `connectSession`，CANCELLED 不弹错误；旧请求不会把新连接的 phase 清回 IDLE。
  - `open()` / `cancel()` / `resetBrowsing()` / 删除连接时取消在途连接并清空 connectingConnectionId。
- `Index.ets`：删除 `nasOpening` 全量拦截；同一 `connectingConnectionId` 重复点击忽略，其他连接可直接发起并覆盖旧尝试。
- `CollectionRow` / `CollectionCard`：新增 `loading`，用 LoadingProgress 替代前置图标/封面。
- `SongListView.GroupItem()`：NAS 连接行/卡片按 `vm.nasImporter.connectingConnectionId === group.key` 传入 loading。
- `docs/webdav-import.md` 补充连接中 loading 与切换取消约定。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- V1/V2：334 文件 0 violation；失效层：334 文件 0 violation；静默 catch：89 empty / 89 marked / 0 unmarked。
- 单测：既有套件执行成功，仅既有 `FolderSyncGuard.test.ets:18` 失败；本次网络/UI 联动未新增单测。
- `devecocli check arkts`：当前 CLI 不支持（unknown command），已用 build/lint 覆盖。

### 待人工验收

- 保存不存在 IP 的连接，点击后对应行/卡片显示 loading，根列表保持可见。
- loading 期间点其他有效连接：旧 loading 立即消失、新行 loading 出现，旧超时/错误 Toast 不出现，新连接成功打开目录。
- 同一行重复点击不重复请求、不叠加 Toast。
- 只点不存在 IP 等待失败：loading 收起，仅一次连接失败提示。
- 列表/网格两种布局均验证；连接结束或失败后 loading 不残留，后续连接仍正常显示。

## 最新修复：NAS 元数据加载不再触发重新排序

### 实现

- `NasNameOrder.ets`：新增纯函数 `mergeNasSongsPreservingOrder(current, live)`，按当前显示顺序使用最新 Song 对象，新匹配追加末尾，缺失项移除。
- `Index.onMetadata` NAS 分支：不再用重新排序后的 `detailSongs` 整表回写，改为 `mergeNasSongsPreservingOrder(current, live)` + `setItemsIfChanged` + `notifyRange`；元数据只更新行内容，不改变顺序。
- `IndexDetailPresenter.detailIndexLetters/detailLetterFirstIndex`：增加可选 `displaySongs`；`Index` 对 NAS 传入当前数据源顺序，保证索引条与冻结列表一致。
- `NasNameOrder.test.ets`：新增顺序保持、追加/移除、空列表合并用例。
- `docs/webdav-import.md` 补充 NAS 元数据不重排约定与手工验证项。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- V1/V2：334 文件 0 violation；失效层：334 文件 0 violation；静默 catch：89 empty / 89 marked / 0 unmarked。
- 单测：`hvigorw ... test` 执行成功；新增 `nas_name_order` 顺序保持合并用例无失败输出；仅既有 `FolderSyncGuard.test.ets:18` 失败。
- `devecocli check arkts`：当前 CLI 不支持（unknown command），已用 build/lint 覆盖。

### 待人工验收

- NAS 目录元数据陆续返回：行位置不跳动，标题/歌手/封面原地更新。
- 点击排序/切换方向：按当前元数据重新排序。
- 下拉刷新/重新进入目录：重新排序一次，之后元数据补齐不再重排。
- 搜索变化：已有行相对顺序保持，新匹配追加末尾；清除搜索恢复当前排序。
- NAS 首字母索引跳转与显示顺序一致；本地列表排序无回归。

## 最新功能：NAS 文件顺序排序

### 实现

- `Song.ets`：`SongSortMode` 新增 `REMOTE_ORDER = 9`，`sortModeFromNumber` 增加映射。
- `LibraryTypes.ets`：`NAS_SORT_OPTIONS` 首项新增「文件顺序」（`sort_remote_order`，方向 KEEP）。
- 中英文新增 `sort_remote_order`（文件顺序 / File order）。
- `NasNameOrder.ets`：新增纯函数 `orderNasRemoteResults`，升序保持远端顺序、降序反向；`Index.sortSongListForUi` 对 NAS 远端顺序分支直接使用。
- `Index.applyNasEntrySortMode()`：进入 NAS tab（`onLibraryTabChange`）与打开连接成功时把 `detailSortModes[NAS]` 设为 `REMOTE_ORDER`；首次进入默认升序，后续保留方向。
- `NasNameOrder.test.ets` 增加远端顺序升/降/空用例；`LibraryModel.test.ets` 增加 9 → REMOTE_ORDER 映射。
- `docs/webdav-import.md` 补充远端顺序行为与手工验证项。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- V1/V2：334 文件 0 violation；失效层：334 文件 0 violation；静默 catch：89 empty / 89 marked / 0 unmarked。
- 单测：`hvigorw ... test` 执行成功；新增远端顺序与映射用例无失败输出；仅既有 `FolderSyncGuard.test.ets:18` 失败。
- 显示名已改为「文件顺序」/「File order」；`sort_remote_order` key、`REMOTE_ORDER` 枚举与排序逻辑保持不变。
- `devecocli check arkts`：当前 CLI 不支持（unknown command），已用 build/lint 覆盖。

### 待人工验收

- 进入 NAS 目录：排序面板默认「文件顺序」，列表与服务器返回顺序一致。
- 降序整体反向，再升序恢复远端顺序。
- 手动切换名称/添加时间后离开 NAS 再进入：自动回到文件顺序。
- 在 NAS 根列表打开另一个连接：新目录同样默认文件顺序。
- 元数据加载不跳动；播放全部/连续播放顺序与当前远端顺序一致；本地排序无回归。

## 最新修复：NAS 列表行下载覆盖层偏移

### 根因与修复

- 根因：`CoverDownloadRing` 默认环直径 `coverDimension + 4`（行内 52vp > 封面 48vp），超出封面的子节点会把覆盖层居中框撑大；`SongRow` 封面 Stack 又用 `Alignment.BottomEnd` 定位覆盖层，导致遮罩/loading/环整体偏移。网格卡片环内缩（`coverSize - 16`），不会超框，因此只有列表行复现。
- `CoverDownloadRing`：新增 `ringDiameter()`，未传 `ringSize` 时等于 `coverDimension`，并用 `Math.min(requested, coverDimension)` 封顶；更新 `ringSize` 注释。
- `SongRow`：显式传 `ringSize: Theme.ROW_COVER`；封面 Stack 对齐 `BottomEnd` → `Center`（badge 均用 `.position()`，不受影响）。
- `SongCard`、`RingProgress`、`CoverArt` 未改。

### 自动验证

- `devecocli check arkts`：当前 CLI 不支持（unknown command 'arkts'，exit 1），已用 build + lint 覆盖。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 本次仅 UI 几何调整，未新增单测。

### 待人工验收

- NAS 目录列表布局慢速下载：遮罩、loading、进度环三者同心，环贴住 48vp 圆形封面边缘，无整体偏移。
- 排队：空环 + download 图标居中；导入/完成：满环 + check 居中。
- 网格卡片内缩环、云音频下载遮罩、迷你播放器环无回归。
- 若真机上线宽导致环外缘发虚，可把行内环改为 `Theme.ROW_COVER - 2`。

## 最新功能：空曲库时禁用搜索/布局/排序/管理

### 实现

- `LibraryTypes` 新增纯函数 `songRootActionsDisabled(viewMode, detailView, libraryEmpty)`：空库且非详情时，歌曲/文件夹/歌手/专辑根页返回 true；歌单/NAS 返回 false。
- `LibraryModel.test` 新增 3 组用例：空库四种依赖歌曲根页、歌单/NAS、非空库与详情页。
- `LibraryPageView` 新增 `rootActionsDisabled()`（读取 `state.viewMode`、`headerHost.detailView()`、`rootHost.isLibraryEmpty()`），下传给 `PlayAllHeader` 与悬浮页头。
- `LibraryFloatingHeaderView` / `LibraryHeaderView` 透传 `rootActionsDisabled`。
- `LibraryHeader`：根页搜索图标与布局切换在空库根页禁用；歌单/分组详情搜索保持原样。
- `PlayAllHeader`：排序与进入管理按钮按 `TEXT_3 + DISABLED_ACTION_OPACITY + enabled(false) + 点击拦截` 置灰，补 `disabled_a11y`；管理模式「全选/完成」保持可用。
- `HeaderActionButton`：disabled 时补 `accessibilityStateText`。
- 范围：歌单与 NAS 根页、详情页、导入(+)、设置、标签切换、源筛选保持可用。

### 自动验证

- `devecocli check arkts`：当前 CLI 不支持（unknown command），以 build + lint 覆盖。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 单测：按用户要求取消，未执行 `hvigorw ... test`；新增 `songRootActionsDisabled` 用例待后续运行。

### 待人工验收

- 空库时歌曲/文件夹/歌手/专辑根页：搜索、布局、排序、管理四个图标灰态且点击无响应；「播放全部 0」仍灰。
- 歌单与 NAS 根页控件保持可用；导入(+)、设置、标签切换可点。
- 空态「导入音乐」导入一首后四个按钮立即恢复。
- 歌单/分组详情按钮正常；管理模式删完最后一首后「完成」仍可退出。

## 最新调整：管理模式移除完成按钮、标题仅显示数量

### 实现

- `PlayAllHeader`：删除管理态右侧的「完成」(check) 按钮；保留排序与全选。退出管理统一走页头返回（`onExitManage → Index.exitManage()`）或系统返回（`onBackPress` 在 manageMode 时调用 `exitManage()`），两者都会清空选中并恢复进入前的滚动位置。
- 折叠屏外屏紧凑模式页头隐藏时，仅系统返回可退出管理。
- 资源：`selected_items` 中文由「已选中 %d 项」改为「%d 项」，英文由「%d selected」改为「%d items」；管理页标题（`Index.pageTitle()`）直接显示数量。

### 自动验证

- `devecocli check arkts`：当前 CLI 不支持（unknown command），以 build + lint 覆盖。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。

### 待人工验收

- 管理模式操作行只有排序 + 全选，无完成按钮；页头返回/系统返回均退出管理并恢复滚动位置。
- 管理页标题显示「N 项」（英文「N items」），随选中数量变化。
- 歌单详情、分组详情、NAS 歌曲/连接管理同样生效；折叠屏外屏紧凑模式依赖系统返回。

## 最新调整：置灰/恢复加入动画

### 实现

- `Theme` 新增 `D_DISABLED = 200`，统一用于禁用态过渡。
- `TapButton` 内置禁用动画：新增 `disabled`、`dimColor`、`disabledProgress` 与 `@Monitor('disabled')`；根节点透明度 1 ↔ 0.4，图标用 `color`/`dimColor` 双层交叉淡入；`.enabled(!disabled)`、点击拦截与 `disabled_a11y` 一并收敛到组件内。未传 `dimColor` 的其它调用点保持单图标与原行为。
- `HeaderActionButton` 改为向 TapButton 传 `disabled: this.disabled`、`dimColor: Theme.TEXT_3`，删除自身的瞬时颜色/透明度/enabled 逻辑。
- `PlayAllHeader` 排序与进入管理改传 `disabled` + `dimColor`；播放全部标题新增 `titleDim`，`playAllDisabled` 变化时 200ms 过渡到 0.44 透明度（≈ 原 TEXT_3 观感）。
- `PlayCircle` 的 `dimmed` 改为动画：`ACCENT`/`WHITE_08` 双层圆底与 `ON_ACCENT`/`TEXT_3` 双层图标交叉淡入；播放页/迷你播放器不传 `dimmed`，行为不变。

### 自动验证

- `devecocli check arkts`：当前 CLI 不支持（unknown command），以 build + lint 覆盖。
- `devecocli build`：BUILD SUCCESSFUL（exit 0，含本次动画改动）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 单测：`hvigorw ... test` 执行成功；仅既有 `FolderSyncGuard.test.ets:18` 失败。

### 待人工验收

- 有歌→空库：搜索/布局/排序/管理、播放全部圆底与标题同时平滑变灰；导入恢复时反向平滑，无颜色硬切。
- 深色/浅色主题：禁用终态与改前一致（播放全部标题浅色为主题近似中灰）。
- 进入/退出管理模式：页头加号/设置/布局置灰平滑；播放全部整组 manageMode 透明度保持原行为。
- 读屏仍朗读「不可用」；设置面板/其它 TapButton 页面、播放页/迷你播放器无回归。

## 最新修复：删除歌曲弹窗按云端状态分开提示

### 实现

- `CloudSyncBadgeState` 新增 `cloudSyncBadgeHasCloudData`：`UPLOADED`/`CLOUD_AND_LOCAL`/`UPLOADING`/`DOWNLOADING`/`LOADING` 视为云端有数据；`HIDDEN`/`NOT_UPLOADED` 为否。
- `SelectionActionHost` 新增 `cloudSyncedSongCount(ids)`；`Index.buildSelectionActionHost` 用 `vm.songById` + `cloudSyncBadgeState` 实现。
- `SelectionActionController.confirmDelete`：单曲/多选按是否含已同步歌曲选择 `_cloud`/`_local` 文案；多选任一已同步即用云端提醒。
- 资源：新增 `delete_song_message_one_local/_cloud` 与 `delete_song_message_many_local/_cloud`（中英双份）；删除旧 `delete_song_message_one/many`。
- 文案明确「不会删除设备上的原始音乐文件」；已同步歌曲额外提示云端记录删除且不可恢复。

### 自动验证

- `devecocli check arkts`：当前 CLI 不支持（unknown command），以 build + lint 覆盖。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 单测：`hvigorw ... test` 执行成功；新增 `cloudSyncBadgeHasCloudData` 用例无失败；仅既有 `FolderSyncGuard.test.ets:18` 失败。

### 待人工验收

- 未登录/云同步关闭、或歌曲角标未上传：删除弹窗只提示从曲库移除、不删原始文件。
- 云+本地/仅云端/上传中/下载中：弹窗额外提示云端记录删除且不可恢复。
- 多选混合：出现云端提醒文案；单曲更多菜单删除与多选一致。
- 删除后设备原始音乐文件仍存在；取消、歌单/连接删除、屏蔽弹窗无回归。

## 最新修复：未登录时置灰云端管理入口

### 实现

- `SettingsSections.ets` 云同步分组「云端管理」行增加 `rowEnabled: this.loggedIn`；未登录时整行 0.4 透明度、`enabled(false)`、点击被拦截，与其它同步项禁用观感一致。
- 登录后恢复可用；按确认策略，登录但云同步开关关闭时仍可进入云端管理（不跟随 `cloudSyncEnabled`）。
- 复用 `SettingsRow` 既有禁用实现，无资源、参数或面板逻辑改动。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion；SettingsSections 第 390 行既有自定义组件性能提示）。
- 本次仅 UI 启用态调整，未新增单测。

### 待人工验收

- 登出账号/全新未登录：设置页「云端管理」整行灰态，箭头变暗，点击无响应。
- 登录后：该行恢复颜色并可进入云端管理；云同步开关关闭时仍可用（预期）。
- 设置页保持打开时登出：该行立即变灰，无需重开设置。
- 其它同步项、云端管理面板操作无回归。

## 最新调整：同步设置项置灰/恢复加入过渡

### 实现

- `SettingsRow` 新增 `@Local rowOpacity`，`aboutToAppear` 按 `rowEnabled` 初始化终态；`@Monitor('rowEnabled')` 用 `animateTo(Theme.D_DISABLED = 200ms, Theme.EASE)` 过渡到 1 / `DISABLED_ACTION_OPACITY`。
- 行透明度改用 `rowOpacity`；`.enabled(rowEnabled)`、点击守卫、Toggle/SyncAction 的启用逻辑保持即时。
- 目前仅同步分组四项传入 `rowEnabled`（手动同步、仅 WiFi、自动上传、云端管理），动画只作用于这些行；初始进入设置页不播放多余淡入。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 本次仅 UI 动效调整，未新增单测。

### 待人工验收

- 云同步开关开/关：手动同步、仅 WiFi、自动上传三行平滑置灰/恢复，约 200ms。
- 设置页保持打开时登出/登录：「云端管理」行平滑置灰/恢复。
- 灰态期间点击/开关仍立即不可用；恢复后功能正常。
- 未传 `rowEnabled` 的其它设置行无观感变化。

## 最新调整：删除歌曲弹窗文案（云端/本地统一）

### 实现

- 云端单曲：`仅移除曲库及删除云端记录，不会删除设备上的音乐文件。`
- 云端多选：`将从曲库移除选中的 %d 首歌曲，不会删除设备上的音乐文件；其中已同步云端的歌曲会同时删除云端记录。`
- 本地单曲：`仅从曲库移除，不会删除设备上的音乐文件。`
- 本地多选：`将从曲库移除选中的 %d 首歌曲，不会删除设备上的音乐文件。`
- 英文同步去掉 “can't be restored” 与 “Original”；云端单曲为 “Removes this song from your library and deletes its cloud record. Music files on your device won't be deleted.”，多选为对应复数。
- 资源位置：base/en_US `string.json`、`plural.json`；判定逻辑与弹窗结构未改。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 仅资源文案，无新增单测。

### 待人工验收

- 删除已同步单曲/多选：显示云端新文案，无“不可恢复”、无“原始”。
- 删除纯本地单曲/多选：显示本地新文案，无“原始”。
- 多选混合：云端文案，`%d` 正确替换。
- 英文界面：新译文完整，无 “can't be restored”“Original”。

## 最新调整：曲库列表末尾加入安全净空

### 实现

- `Theme` 新增 `LIST_END_SAFE_GAP = 16`。
- `Index` 新增 `libraryListEndOffset()`：以 `safeBottom + 16` 作为最小末尾留白；管理模式下取 `max(LIST_END_MANAGE = 104, ...)`，有迷你播放器时取 `max(LIST_END_MINI = 104, ...)`。
- `rootGridContentEndOffset()` 与 `detailContentEndOffset` 统一改为调用该函数；所有曲库根页/详情列表（歌曲行/卡片、歌单、文件夹/歌手/专辑、NAS）通过现有 `GridSurface.contentEndOffset` 生效。
- 迷你播放器/管理栏位置、104vp 既有留白、`SongRow`/`SongCard` 组件本身均未改。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 仅布局留白调整，无新增单测。

### 待人工验收

- 手势导航、无迷你播放器：歌曲行/卡片与各详情列表滚到底，最后一项与手势条之间保留约 16vp + 安全区净空。
- 有迷你播放器/管理模式：末尾仍为 104vp，最后一行在播放器/管理栏上方约 16vp，无双重留白。
- 三键导航/平板/横屏：安全区为 0 时仍有 16vp 净空；无多余空白。
- 歌单、文件夹/歌手/专辑根页集合列表同样生效，无布局回归。

## 最新诊断：删除当前已下载云歌曲后迷你播放器残留（仅日志）

### 复现路径

登录 → 下载云歌曲并自动播放 → 关闭云同步 → 在曲库管理栏删除当前歌曲 → 列表移除但迷你播放器继续显示/播放。

### 已加日志（无行为改动）

- `PlayerViewModel` 的 `removeSongs` / `removeCloudOnlyEntries` host 包装：start/done 记录 ids、currentIndex、songs 数量、currentSong、onlineSong、playing。
- `LibraryMutationController.removeSongsInternal` / `removeCloudOnlyEntries`：入口、removingCurrent、removed/remaining、stop begin/done、早退、完成后的 index。
- `PlayerViewModel.handleCloudSyncDisabled`：关闭云同步时的 currentIndex、current id、cloudOnly、playing 及分支。
- `MiniPlayer.aboutToAppear` / `@Monitor('currentSongId')`：记录 currentSongId、title、index。
- 日志 TAG `NightSea`，scope 为 `[SongRemoval]` / `[MINI_DEBUG]`。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 已安装并启动到 HUAWEI Mate 80 Pro（192.168.3.101:35525）。

### 测试方法

1. 登录华为账号 → 下载云歌曲并等待自动播放（迷你播放器出现）。
2. 设置 → 关闭「云同步」→ 回曲库确认这首歌仍在列表。
3. 管理 → 选中正在播放的歌 → 底部红色垃圾桶 → 删除。
4. 删除后立刻执行：
   `& "$env:APPDATA\npm\devecocli.cmd" log --level I --tail 2000 --bundle-name com.mkdir800.nightsea --device 192.168.3.101:35525 > .ai/evidence/mini-residual.log`
   再执行 `Select-String -Path .ai/evidence/mini-residual.log -Pattern 'SongRemoval|MINI_DEBUG'`。
5. 回传过滤后的 `[SongRemoval]` / `[MINI_DEBUG]` 行，并说明删除后是否仍有声音。

### 待日志回传

- 确认 `removingCurrent` 是否命中、`stop begin/done` 是否执行、删除后 currentSong/onlineSong/currentIndex，以及 MiniPlayer currentSongId 是否变化。

## 最新修复：删除当前歌曲后迷你播放器选中隐藏歌曲

### 根因（日志确认）

- 日志：`removeSongs start ... removingCurrent=true ... stop begin/done ... removeSongs done index=1 songs=27`；随后 `MINI_DEBUG currentSongChanged id=630f... title=Pistol Packin' Mama index=1`。
- 删除本身已停止播放；问题在删除后按**原始 songs 下标**取下一首。关闭云同步后 `cloudOnly` 歌曲仍保留在 `songs`，但被 `visibleSongs()` 隐藏；`nextIndexAfterRemoval` 命中了隐藏歌曲，迷你播放器因此显示列表中不存在的歌。

### 实现

- `PlayerQueries` 新增 `nearestVisibleIndex(songs, blockedIds, cloudHidden, startIndex)`：从 startIndex 向后找最近可见歌曲，找不到再向前；跳过屏蔽与云端隐藏的 cloudOnly；全部不可见返回 -1。
- `LibraryMutationHost` / `PlayerHostContext` / `PlayerHosts` 增加 `nextVisibleIndexIn`；`PlayerViewModel` 用 `blockedIds + isCloudSongsHidden()` 实现。
- `LibraryMutationController.removeSongsInternal` / `removeCloudOnlyEntries` 改用该函数选择新当前歌曲；无可见歌曲时 `currentIndex=-1`、清 lastSongId/position，迷你播放器隐藏。
- 诊断日志 `[SongRemoval]` / `[MINI_DEBUG]` 暂保留。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 单测：执行成功；新增 `nearest_visible_index_skips_hidden_and_falls_back` 无失败；仅既有 `FolderSyncGuard.test.ets:18` 失败。
- 已安装并启动修复包到 HUAWEI Mate 80 Pro（192.168.3.101:35525）。

### 待人工验收

- 登录 → 下载云歌并播放 → 关闭云同步 → 管理删除当前歌：播放停止；迷你播放器切到列表中可见的下一首（暂停 0:00）或隐藏，不再显示隐藏的 cloudOnly 歌。
- 先屏蔽下一首再删除当前歌：跳过屏蔽歌，选择后面最近的可见歌。
- 剩余歌曲全部不可见：迷你播放器隐藏。
- 删除非当前歌曲、队列 X、歌单移除、云端管理删除云端副本：行为不变。

## 最新修复：关闭云同步时删除只清本地 + 清理诊断日志

### 根因

- `songRemovalOptions(USER)` 无条件设置 `tombstoneSongMetaRows` / `deleteCoverRows` / `deleteSongFileRows` / `deleteSongLyricRows` / `deleteCloudAudioBlobs`；`cleanupCloudRemovedSongs` 不检查 `cloudSyncService.isEnabled()`，所以关闭云同步后删除仍会删除云端记录/数据。

### 实现

- `songRemovalOptions(reason, cloudSyncEnabled = true)`：同步关闭且 reason !== `REMOTE_DELETE` 时清空全部云端行/blob 选项；本地副本（`deleteCloudAudioCopies` / `deleteCloudLibraryCopies`）与 playlist 引用仍按 reason 清理。
- `LibraryMutationHost` / `PlayerHostContext` / `PlayerHosts` / `PlayerViewModel` 增加 `isCloudSyncEnabled`（`cloudSyncService.isEnabled()`）；`removeSongs` / `removeCloudOnlyEntries` / `pruneMissingSongs` 传入该状态。
- `SelectionActionHost.canDeleteCloudRecords`（Index → `cloudSyncService.isEnabled()`）；删除弹窗仅在同步开启且含已同步歌曲时使用云端文案，否则使用本地文案。
- 诊断日志清理：移除 `PlayerViewModel` / `LibraryMutationController` 的 `[SongRemoval]` 与 MiniPlayer `currentSongChanged` 日志，恢复 `removeSongs` / `removeCloudOnlyEntries` 单行委托与 `handleCloudSyncDisabled` 原逻辑；保留 `nearestVisibleIndex` 修复。
- `SongRemovalOptions.test` 新增同步关闭用例。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 单测：执行成功；新增同步关闭选项用例无失败；仅既有 `FolderSyncGuard.test.ets:18` 失败。
- 已安装并启动到 HUAWEI Mate 80 Pro（192.168.3.101:35525）。

### 待人工验收

- 登录 → 下载云歌并播放 → 关闭云同步 → 删除当前歌：弹窗为本地文案；本地条目移除；云端管理仍能看到该云端记录；重新开启同步后可能恢复。
- 同步开启时删除已同步歌曲：仍提示云端删除并删除云端记录。
- 同步关闭下多选/未登录删除：本地文案，无云端写操作。
- 删除当前歌后仍选最近的可见歌；本次新增的 `[SongRemoval]` / MiniPlayer 切换日志不再输出。

## 最新 UI 调整：下载 loading 颜色统一 + NAS 空态文案 + 全标签刷新指示器

### 实现

- `SongCard`：NAS `CoverDownloadRing` 的 `loadingColor` 与云端 `DownloadingOverlay` 的 `spinnerColor` 改为 `Theme.ACCENT`；列表行、云端管理面板原本已是 ACCENT。
- 新增 `no_matching_connections` 中英文资源（`没有匹配的连接` / `No matching connections`）。
- NAS 根页搜索空态标题改用 `no_matching_connections`；空连接状态按钮改为“添加连接”，动作改为 `onAddConnection`（直接打开 WebDAV 添加表单）。
- `SongListView` / `CategoryDetailView` / `PlaylistsView` 全部传 `showRefreshIndicator: true`：曲库 6 个标签页及所有二级页下拉统一显示 ACCENT 转圈；`ListSurface`（WebDAV 连接列表/歌单歌曲编辑器）仍保持静默。
- `GridSurface` 注释同步更新；`CategoryDetailView` 移除不再使用的 `LibraryView` 导入。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 已安装并启动到 HUAWEI Mate 80 Pro（192.168.3.101:35525）。

### 待人工验收

- 歌曲/歌单/歌手/专辑/文件夹/NAS 六个标签页及任意二级页下拉：都显示同一个 ACCENT 转圈；空闲状态顶部无多余空白。
- NAS 根页搜索不存在的连接名：空态为“没有匹配的连接”。
- NAS 空连接状态（如可触发）：按钮为“添加连接”，点击打开 WebDAV 添加表单。
- 网格卡 NAS 下载与云端拉取 spinner 均为 ACCENT 绿色；列表行与云端管理面板保持绿色。

## 最新修复：自签名 HTTPS 在线播放前置拦截

### 根因

- `playNasOnline()` 先执行 `onlineQueue.setSongs()`、`setOnlineSong()`、`isPlaying = true`，之后才异步进入 `startOnlineTarget()` 检查自签名并弹 toast；此时迷你播放器已切到新歌。

### 实现

- `WebDavConnection` 新增纯函数 `isSelfSignedTlsConnection(connection)`（`useTls && allowSelfSigned`）。
- `WebDavImportController.isSelfSignedTls(connectionId)`：通过 `connectionForId()` 查询（含 retired 连接）。
- `PlayerViewModel.playNasOnline()` 在任何状态变更前按 `startId` 找到目标歌曲：
  - 找不到：弹 `online_playback_unavailable` 并返回 false；
  - 自签名 HTTPS：弹 `webdav_stream_self_signed_unsupported` 并返回 false，不修改队列/当前歌曲/播放状态；
  - `setSongs` 失败也统一弹 `online_playback_unavailable`。
- `Index.playDetailAll()` 移除重复的 `online_playback_unavailable` 提示，失败提示统一由 VM 负责。
- `startOnlineTarget()` 原自签名守卫保留，作为恢复/切歌边缘路径的防御。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 单测：新增 `detects_self_signed_tls_connection`、`marks_self_signed_https_stream` 无失败；仅既有 `FolderSyncGuard.test.ets:18` 失败。
- 已安装并启动到 HUAWEI Mate 80 Pro（192.168.3.101:35525）。

### 待人工验收

- 自签名 HTTPS 连接下，先播放任意本地/HTTP 歌曲，再点击 NAS 在线歌曲：立即出现“该连接使用自签名证书…”toast；迷你播放器仍显示原歌曲并继续播放。
- 自签名 HTTPS 目录点“全部播放”：只弹一次 toast，不切队列/迷你播放器。
- HTTP 或受信任 HTTPS 连接：在线播放正常，无提前拦截。

## 最新修复：同封面切歌时背景不重载、不播放切换动画

### 根因

- `Background.loadCover()` 在切歌时只要已有背景就无条件执行 `startSequentialCoverFade()`，没有比较新旧封面路径；同专辑/同图片的封面文件按内容 hash 去重为同一 `cv_<hash>.png`，路径相同仍会淡出再淡入。

### 实现

- `Background.loadCover()` 在加载新 `pixelMap` 前增加同封面早退：
  - 条件：`songChanged && hasCover && pixelMap !== undefined && fadeTimer < 0 && pendingPixelMap === undefined && coverLoader.isLoaded(path)`；
  - 命中后复位 `currentOpacity = 1`、`coverOpacity = Theme.BG_COVER_OPACITY` 并返回，不重新解码、不执行切换动画。
- 无封面歌曲沿用 `__default_artwork__` sentinel，两首无封面互切同样不闪。
- 不同封面、无封面→有封面、浅色模式、`coverVersion` 单曲封面补全行为保持不变。
- 快速连续切歌时若仍有未完成淡出/淡入，继续走原逻辑，避免 `loadedPath` 已先行更新导致显示旧图。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion；Background.ets 新增一条 effectKit blur 建议）。
- 单测：执行成功；仅既有 `FolderSyncGuard.test.ets:18` 失败。
- 已安装并启动到 HUAWEI Mate 80 Pro（192.168.3.101:35525）。

### 待人工验收

- 同专辑/同封面路径歌曲连续上一首/下一首：背景不闪、不淡出淡入。
- 切换到不同封面歌曲：保留原淡出→换图→淡入动画。
- 两首无封面歌曲互切：背景不闪；无封面→有封面正常淡入。
- 快速连续切多首再回到同封面：最终背景与当前歌曲一致，无错图/半透明残留。
- 浅色模式切歌行为不变。

## 最新清理：零引用死代码（安全范围）

### 删除

- `WebDavImportController`：`toggleSelect` / `selectAll` / `clearSelection` / `selectedCount` / `selectedEntries`，以及只写不读的 `progressDone` / `progressTotal` / `currentName`；`downloadAndImport(entries)` 改为必填并删除不可达的 `selectedEntries()` 回退。
- `WebDavBrowserItem`：移除未使用的 `@Trace selected` 与 `@ObservedV2`，简化为普通条目包装。
- `PlayerViewModel`：删除 `isReady()` / `favoriteIds()` / `artists()` / `albums()`，以及失效的 `UNKNOWN_ARTIST/ALBUM`、`collectArtists/Albums` 导入。
- `OnlinePlaybackQueue.currentIndex()`、`WebDavPath.joinRemotePath()`、`SheetSession.open()/isOpen()`。

### 保留

- 测试专用 helper：`nextIndexAfterRemoval`、`flattenSongGroups`、`collectFolders/Artists/Albums`、`remoteParentPath`、`parseId3Cover`、`mp3FrameLength`、`SONG_LYRIC_COLUMNS`。
- 迁移/旧版本兼容代码、`errorKindForStatus` 防御分支。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（16 warning / 1 suggestion）。
- 单测：执行成功；仅既有 `FolderSyncGuard.test.ets:18` 失败。
- `devecocli run --skip-build`：安装成功；启动被设备锁屏拦截（`10106102`），需解锁后重试。

### 待人工冒烟

- NAS 连接 → 浏览目录 → 选中/全选 → 下载导入；目录、选中、下载队列、进度遮罩、导入完成正常。
- NAS 根页/目录下拉刷新、在线播放、下载导入正常。
- 播放器页、歌词页、迷你播放器无回归。

## 最新修复：FolderSyncGuard 部分扫描用例参数语义

### 根因

- `shouldKeepPartialScan` 把 `ratio` 当分母（`scanned * ratio < existing`），生产常量 `FOLDER_SCAN_PROTECT_RATIO = 2`；测试传 `0.5`，按比例语义断言，导致 `6/10` 用例实际 true、期望 false。

### 实现

- `FolderSyncGuard.test.ets` 四个参数从 `0.5` 改为 `2`，并注明 `ratio` 是分母；生产逻辑不变。

### 自动验证

- `hvigorw ... test`：BUILD SUCCESSFUL，全量单测通过，无失败用例（原 `FolderSyncGuard.test.ets:18` 已修复）。
- 未改生产代码，文件夹同步行为不变。

## 最新重构：拆分 WebDavImportController

### 拆分结果

- controller 从 1080 行降到 898 行；`@Trace` 字段与公开 API 全部保留，浏览会话仍留在 controller。
- 新增 `WebDavConnectionRepository`：连接列表、密码缓存、Secret 保存/删除、流地址。
- 新增 `WebDavDownloadService`：批次下载、临时文件创建/清理；通过 `WebDavDownloadRequest` 回调进度、临时文件与取消。
- 新增 `WebDavDownloadQueue`：入队去重、取消回插、取批次。
- 新增 `WebDavImportRules`：连接比较/克隆/查找、已有下载键、ImportSource 构建。
- `ImportSource` 移到 `model/ImportSource.ets`，避免下载服务依赖 ImportController。

### 行为保持点

- 取消/部分导入：保留 `cancelledAt`、`cancelCurrentOnly`、队列回插与 `importSources` 调用顺序。
- 进度：下载服务只发原始进度，controller 继续做 200ms 节流与 session 校验。
- 临时文件：下载成功即通过 `onTempFile` 登记，关闭面板时仍能立即清理。
- 错误：服务记录最后一个失败错误，controller 统一 `handleError`。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（16 warning / 1 suggestion，均为既有项）。
- 单测：418 个用例全部通过，0 failure / 0 error；新增 `webdav_import_rules` 5 条、`webdav_download_queue` 3 条全绿。

### 待人工冒烟

- 设置页 WebDAV 连接新增/编辑/测试/删除，密码保留行为。
- NAS 浏览、返回/刷新、单首/多首下载、排队、取消、部分导入、完成标记、自签名在线播放拦截。
- 播放器/迷你播放器无回归。

## 最新调整：封面暂停徽标线宽

- `PlayingBadge` 的暂停图标从 `Theme.ICON_STROKE_BOLD`（Medium）改为 `Theme.ICON_STROKE_THIN`（Regular），播放三角保持原档位；尺寸、位置、动画不变。
- 自动验证：`devecocli build` BUILD SUCCESSFUL；lint 0 error（既有 16 warning / 1 suggestion）。
- 待人工对比：列表/卡片小徽标与大徽标，暂停竖线不再明显粗于三角。

## 最新调整：NAS 在线歌曲封面来源徽标

- 新增 `NasBadge`（外接盘图标、ACCENT 圆底），仅 NAS 在线音频文件显示，不显示在 NAS 文件夹或已导入本地歌曲上。
- `SongCard`/`SongRow` 增加 `nasOnline` 参数，在原有云端角标之外独立叠加 NAS 徽标；当前 NAS 在线条目的云端角标为 `HIDDEN`，不会重叠。
- `CategoryDetailView` 通过 `song.onlineOnly && leadingIconForSong(song).length === 0` 传入 `nasOnline`。
- 新增中英文 `nas_online_a11y`，`songA11yLabel` 追加 NAS 来源朗读。
- 自动验证：build BUILD SUCCESSFUL；lint 0 error（既有 16 warning / 1 suggestion）；单测 418/418 通过。
- 待人工看：NAS 列表/网格布局、文件夹行、本地歌曲、下载中的徽标叠加。

## 最新任务：歌曲列表封面加载性能优化（P0/P1，P2 单行刷新）

### 实现

- 新增 `service/cache/CoverDecodeQueue.ets`：优先队列（高优先级先出、同优先级 FIFO、跳过取消项）+ `CoverRequestOwners` + `CoverOwnerLedger`，纯类可 host 单测。
- 新增 `common/CoverSizes.ets`：物理像素向上量化到 `96..2048` 固定档位。
- `CoverAccess` / `CacheService`：新增 `getCachedCoverHit`、`acquireCover`、`releaseCover`。
- `CoverCacheStore`：
  - 请求改为 `priority/seq/owners/cancellable/state`，同一 `path@size` 共享 Promise。
  - `acquireCover` 列表可见行使用（可取消）；`loadCover` 保持签名并标记不可取消，Background/AudioMetadataWriter 不受行 release 影响。
  - 排队请求 owner 归零时 resolve `undefined` 并移除；活动请求保留到解码结束，`finally` 做身份校验避免误删新 Promise。
  - 内存缓存拆 `<=256` 缩略图池（512 条/48MB）与 `>256` 大图池（64 条/128MB），精确命中跨池查找。
  - PNG 校验移入 `CoverDecodeTask` worker；worker 返回空且主线程确认文件不完整时直接删除，不进入本地宽容解码；完整但解码失败才走本地兜底。
- `CoverDecodeTask`：新增 `validatePng` 参数，在 worker 内读头尾校验 PNG。
- `CoverArt`：
  - acquire 只在 `load()` 内、90ms 防抖与 `isLoaded` 检查之后；`aboutToDisappear`/path 变化 release。
  - `applyCachedCover` 改用 `getCachedCoverHit`：尺寸足够 `markLoaded` 短路；不足先显示缓存图并以 priority 1 升级。
  - `targetSize()` 改用 `getUIContext().vp2px` + `quantizeCoverDecodeSize`。
  - `fadeOnPathChange` 分支（MiniPlayer）保持 `loadCover` 现状。
- NAS P2：`NasLibraryAdapter.currentSong()` + `Index.nasDetailIndexById`；`onMetadata` 只对目标行 `notifyRange(index,index)`，对象过期时置脏并在 300ms 节流后统一校正；仅在当前播放歌曲封面变化时 `notifyOnlineCoverChanged()`。
- 新增 `entry/src/test/CoverDecodeQueue.test.ets`、`CoverSizes.test.ets` 并注册 `List.test.ets`。

### 自动验证

- `devecocli check arkts`：当前 CLI 不支持（unknown command 'arkts'），已用 lint/build 覆盖。
- `devecocli check lint --incremental`：0 error；warning 均为既有 datashare/start-window 提示。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- 单测：`hvigorw ... test` BUILD SUCCESSFUL，`427/427` 通过，`CoverDecodeQueue` 6 条、`CoverSizes` 3 条全绿。
- V1/V2：342 文件 0 violation；失效层：342 文件 0 violation；静默 catch：90 empty / 90 marked / 0 unmarked。
- Schema sync：7 表 aligned。
- 未新增权限、路由、数据库 schema、用户可见文案；未提交代码。

### 待人工验收

1. 大曲库 SongRow/网格快速上下甩动后停手：当前屏封面尽快补齐，不再“越滑越晚”。
2. 平板横屏 → 竖屏 → 横屏：已看过的封面直接出现，不整屏闪烁。
3. 播放歌曲后返回列表快速滚动：行缩略图不被 1024 背景图反复挤掉。
4. NAS 大目录滚动：标题/歌手/封面逐行补全时不明显掉帧、行不跳动。
5. 构造截断 PNG：显示默认封面/纯黑占位，不能出现半张图。

## 最新调整：仅 Wi-Fi 上传/下载文件默认开启

### 实现

- `CloudSyncConfigStore.ets`：`CloudSyncCachedConfig.audioWifiOnlyEnabled` 初值与 `readBoolean(KEY_AUDIO_WIFI_ONLY, ...)` 缺省值改为 `true`。
- `CloudSyncService.ets` 与 `PlayerViewModel.ets`：`audioWifiOnlyEnabled` 运行时初值改为 `true`，避免状态加载前/读取失败时短暂放行移动网络。
- 无迁移：已显式保存 `false` 的用户仍读取到关闭；从未设置过该键的用户按开启处理。
- 设置页 UI、文案、权限、`CloudAudioController.canTransferCloudAudio()` 判断逻辑均未改。

### 自动验证

- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- 单测：`hvigorw ... test` BUILD SUCCESSFUL，427/427 通过，0 failure / 0 error。
- V1/V2：342 文件 0 violation；失效层：342 文件 0 violation；静默 catch：90/90 marked；schema：7 表 aligned。

### 待人工验收

1. 全新安装/未保存该偏好：登录并开启云同步后，“仅 Wi-Fi 上传/下载文件”默认为开。
2. 手动关闭后重启应用：仍为关，不被默认值改回。
3. 开启时使用移动网络上传/下载/按需下载：提示“已开启仅 Wi-Fi…”，操作取消。
4. 关闭时使用移动网络：上传/下载正常。
5. 云同步关闭时该行仍按原逻辑禁用；文案与布局无变化。

## 最新功能：NAS 连接元数据加入云同步

### 实现

- 新增 `nasconnections` 表：id/name/host/port/basePath/username/useTls/allowSelfSigned/updatedAt。
- 建表 SQL 接入 `SchemaSql`、`NightSeaDatabase`、`CloudTableRegistry`、`CloudTableSetup` 与 `sync_schema.json`。
- `WebDavConnectionStore` 从 Preferences 改为 `nightsea.db` RDB；保存时按 id 差量 upsert/delete，未变化行不更新时间戳。
- `WebDavConnectionRepository` 保存/删除后触发 `nasconnections` 单表 `SYNC_MODE_NATIVE_FIRST` 同步；表未注册时跳过，不影响本地。
- `PlayerViewModel` 云同步完成后刷新 `webdavImporter`/`nasImporter` 连接列表。
- 密码仍只存本机 `WebDavSecretStore`，云表不包含密码；按用户决定不迁移旧 `nightsea_webdav` Preferences。
- 设置页同步进度表名新增“NAS 连接”。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（既有 16 warning / 1 suggestion）。
- 单测：430/430 通过，0 failure / 0 error；新增 `webdav_connection_sync` 3 条、Schema 断言通过。
- `sync_schema.json` 已解析确认 `nasconnections` 9 字段 / 9 同步字段。

### 待人工验收

1. 同一华为账号两台设备开启云同步，新增/编辑/删除 NAS 连接，另一端在同步完成后跟随变化。
2. 新设备收到的连接没有密码；连接失败后进入设置补录密码，密码不应出现在云表。
3. 关闭云同步时增删改连接，本地重启后保留；重新开启后补同步。
4. 同步进度/失败提示显示“NAS 连接”。
5. 旧 Preferences 中的开发期连接不会自动出现（按确认不做迁移）。

## 最新功能：NAS 连接预留密码列 + WebDAV 显式默认端口

### 实现

- `SchemaSql.ets`：`NAS_CONNECTION_COLUMNS` 增加 `password`（位于 `updatedAt` 前）；`CREATE_NAS_CONNECTIONS_SQL` 增加 `password TEXT`；新增 `CREATE_NAS_CONNECTIONS_MIGRATE_SQL`，临时表 `nasconnections_migrate` 使用完全相同的标准列顺序。
- `SchemaVersion.ets`：`LOCAL_SCHEMA_VERSION` 4 → 5。
- `NightSeaDatabase.ets`：`runMigrations` 的 `from < 5` 分支改用 `rebuildTablePreservingRows` 重建 `nasconnections`，不再直接 ALTER；旧表缺 `password` 时以 NULL 补齐，行数变化则迁移失败并保留旧表；标准列顺序的库由 `columnsMatch` 直接跳过。
- `sync_schema.json`：`version` 16 → 17；`nasconnections.fields` / `deviceSyncFields` 增加 `password`（Text，可空）。
- `WebDavConnectionSync.ets`：`connectionRowValues` 明确不写 `password`，云端行保持 NULL；新增测试 `does_not_upload_password_field`。
- `WebDavConnectionStore.ets`：SELECT 仍不读取 `password`，并补充注释。
- 密码仍只存本机 `WebDavSecretStore`（AssetStore），本次不上传、不加密、不迁移。
- `WebDavConnection.ets`：新增 `DEFAULT_WEBDAV_HTTP_PORT = 80`、`DEFAULT_WEBDAV_HTTPS_PORT = 443`；默认端口改为 80；`normalizeWebDavConnection` 对缺失/0/非法端口按 TLS 落到 443/80；`isValidWebDavConnection` 要求端口 1..65535。
- `WebDavPath.ets`：`defaultWebDavPort` 使用模型常量；`buildWebDavUrl` / `webDavConnectionSubtitle` 直接使用 `connection.port`，移除 0 兜底（默认端口仍省略 `:port`）。
- `WebDavDedup.ets`：`endpointKey` 直接使用 `connection.port`，不再回退默认端口。
- `WebDavConnectionFormView.ets`：打开表单显示显式端口（历史 0 显示当前协议默认值）；空/非法输入预览与保存回退 80/443，不出现 `:0`；切换 HTTP/HTTPS 时仅在输入为空或等于旧默认端口时跟随 80 ↔ 443，自定义端口保持。
- `WebDavImportController.ets`：`startAdd` 在 `useTls=true` 后设置 `draft.port = 443`。
- 测试更新：`WebDavPath.test.ets`（helper 显式默认端口、非法端口期望 443、新增 `normalizes_missing_port_to_tls_default`）、`WebDavDedup.test.ets`（显式端口语义）、`OnlinePlayback.test.ets`（端口 80）、`WebDavConnectionSync.test.ets`（不写 password）、`SchemaSql.test.ets`（列顺序、password 建表断言、`CREATE_NAS_CONNECTIONS_MIGRATE_SQL` 标准列顺序断言）、`SchemaMigration.test.ets`（新增 `rebuilds_nas_connection_password_in_canonical_order`，验证缺失 password 复制为 NULL）。`List.test.ets` 中原有 `webDavConnectionSyncTest` 注册无需新增。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（16 warning / 1 suggestion，均为既有项；本次文件无新增问题）。
- 单测：`hvigorw ... test` BUILD SUCCESSFUL；`test_result.txt`：434 run / 0 failure / 0 error / 434 pass；新增 `normalizes_missing_port_to_tls_default`、`validates_explicit_port_range`、`does_not_upload_password_field`、`rebuilds_nas_connection_password_in_canonical_order` 全绿；`web_dav_path`、`webdav_dedup`、`webdav_connection_sync`、`schema_sql`、`schema_migration`、`online_playback` 全部通过。
- `sync_schema.json` 解析确认：version=17，`nasconnections` 10 字段 / 10 同步字段，列顺序含 `password`。
- v4→v5 迁移改为标准列顺序重建：升级库最终列为 `...,allowSelfSigned,password,updatedAt`；fresh v5 库由 `columnsMatch` 直接跳过重建；旧表缺 password 时补 NULL，行数变化则迁移失败保留旧表。

### 待人工验收

1. 新增 HTTP/HTTPS 连接：表单端口分别预填 80/443，保存后连接列表副标题不出现 `:0`。
2. 端口为默认值时切换 HTTP/HTTPS：80 ↔ 443 自动跟随；手动填写 8080 等自定义端口后切换保持不变。
3. 编辑历史 0 端口连接：表单显示 80/443（按 TLS），保存后本地与云表为实际端口。
4. 保存/同步连接后检查云表：`password` 列为 NULL，不包含任何密码字符串；本机密码仍可正常连接。
5. 升级安装（已有 v4 开发库）：应用可正常启动并读取旧连接；`nasconnections` 列顺序为 `...,allowSelfSigned,password,updatedAt`，云表注册成功。
6. 回归：NAS 浏览/下载/去重/在线播放 URL 与播放地址行为不变。

## 最新功能：NAS 连接协议预留与密码状态

### 实现

- `WebDavConnection.ets`：新增 `PROTOCOL_WEBDAV='webdav'`、`protocol`（默认 webdav）与 `hasPassword`；normalize 对 protocol 去空格转小写、空值回退 webdav，hasPassword 仅 true 为真；`isValidWebDavConnection` 要求 protocol 非空。
- `WebDavImportRules.ets`：`sameWebDavEndpoint` 纳入 protocol；`cloneWebDavConnection` 复制 protocol/hasPassword。
- `SchemaSql.ets`：`NAS_CONNECTION_COLUMNS` 与 CREATE/MIGRATE SQL 改为 canonical 顺序 `id,name,protocol,host,port,basePath,username,useTls,allowSelfSigned,password,hasPassword,updatedAt`。
- `SchemaVersion.ets`：`LOCAL_SCHEMA_VERSION` 5 → 6。
- `NightSeaDatabase.ets`：`from < 6` 用 `rebuildTablePreservingRows` 重建 `nasconnections`；默认 protocol `'webdav'`、password NULL、hasPassword 0；保留行与 canonical 顺序，标准库由 `columnsMatch` 跳过。
- `sync_schema.json`：version 17 → 18；`nasconnections.fields` / `deviceSyncFields` 增加 protocol、hasPassword。
- `WebDavConnectionSync.ets`：`connectionRowValues` 写入 protocol 与 hasPassword（0/1），仍不写 password；`sameConnectionContent` 纳入 protocol/hasPassword。
- `WebDavConnectionStore.ets`：SELECT 读取 protocol/hasPassword，不读取 password；加载后 normalize/sort。
- `WebDavSecretStore.ets`：新增 `has(connectionId): Promise<boolean | undefined>`；有 secret true、明确 not found false、其他查询异常 undefined。
- 新增 `WebDavPasswordState.ets`：`WebDavPasswordState` 枚举、`WebDavPasswordStatus` 数据类与 `resolveWebDavPasswordState` 纯函数。
- `WebDavImportController.ets`：新增 `@Trace passwordStatuses`、`passwordStatusFor()` 与 `refreshPasswordStatuses()`；open/refreshConnections/saveConnection/deleteConnection 后异步刷新，用代际防止旧结果覆盖。
- `WebDavConnectionRepository.ets`：保存时 `hasPassword = 本机已存在密码 || 原 hasPassword`；新连接空密码为 false，编辑其他字段不会丢失云端“有密码”标记。
- `WebDavConnectionListView.ets`：副标题追加 `· 空密码 / · 密码未同步 / · 已保存密码`，UNKNOWN 不追加；无障碍描述同步；行 key 纳入状态。
- `WebDavConnectionFormView.ets`：密码输入框下显示状态提示；新连接未输入时提示空密码；保存 draft 保留 protocol/hasPassword。
- 新增 base/en_US 文案：`webdav_password_state_empty/local/not_synced`、`webdav_password_empty/local/not_synced_hint`。
- 测试：`SchemaSql.test.ets` 新列顺序与 canonical SQL；`WebDavConnectionSync.test.ets` protocol/hasPassword 序列化且 password 省略；`SchemaMigration.test.ets` 更新为 protocol/hasPassword/password 默认值；`WebDavImportRules.test.ets` 覆盖 protocol 端点与 clone；`WebDavPath.test.ets` 覆盖 protocol/hasPassword normalize；新增 `WebDavPasswordState.test.ets` 并注册 `List.test.ets`。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（16 warning / 1 suggestion，均为既有项；本次文件无新增问题）。
- 单测：`hvigorw ... test` BUILD SUCCESSFUL；`test_result.txt`：439 run / 0 failure / 0 error / 439 pass；新增 `webdav_password_state` 5 条全绿；`schema_sql`、`schema_migration`、`webdav_connection_sync`、`webdav_import_rules`、`web_dav_path`、`online_playback` 全部通过。
- `sync_schema.json` 解析确认：version=18，`nasconnections` 12 字段 / 12 同步字段，顺序为 `id,name,protocol,host,port,basePath,username,useTls,allowSelfSigned,password,hasPassword,updatedAt`。
- 本地 v6 迁移：v5 库补 protocol/hasPassword 并保持 password；v4 库同时补 password NULL；canonical 列顺序与云 schema 一致。

### 待人工验收

1. 新连接不输入密码并保存：设置列表副标题显示“空密码”，云表 `hasPassword=0`、`password` 为 NULL。
2. 设备 A 有密码并同步；设备 B 收到连接后显示“密码未同步”，编辑表单提示重新输入。
3. 设备 B 输入并保存密码：状态变“已保存密码”；仅本机 AssetStore 有密码，云表 `password` 仍为 NULL。
4. 编辑名称/host 不输入密码：`hasPassword` 保持，状态不误降为空密码。
5. 新连接/旧连接加载：protocol 均为 `webdav`，本地与云表均有 protocol/hasPassword 列。
6. 回归：NAS 浏览/下载/端口/在线播放/去重行为不变，表单密码留空仍保留原本机密码。

## 最新重构：连接 basePath 重命名为 rootPath

### 实现

- `WebDavConnection`：`basePath` → `rootPath`（默认 `/`）；`normalizedBasePath` → `normalizedRootPath`；normalize/validation 使用 rootPath；`username` 保持不变。
- `WebDavPath`：`buildWebDavUrl` / `buildWebDavBaseUrl` / `webDavConnectionSubtitle` 使用 `connection.rootPath`；`remoteFolderName` 参数改为 rootPath；`hrefToRemotePath` 中仅表示 URL path 的局部 `basePath` 保留。
- `WebDavDedup`：`webDavStableFileKey(connection, rootPath, remotePath)`。
- `WebDavImportRules`：endpoint 比较、clone、去重键来源、导入 sourceFolder 全部使用 rootPath。
- `WebDavDownloadService`：去重键使用 `connection.rootPath`。
- `WebDavImportController.startAdd`：`draft.rootPath = '/'`。
- `WebDavConnectionFormView`：本地字段改为 rootPath，预览/buildDraft/输入绑定全部跟随。
- `WebDavConnectionStore`：SELECT/列索引/赋值改为 rootPath。
- `WebDavConnectionSync`：同步行 key 与内容比较改为 rootPath。
- `SchemaSql`：`NAS_CONNECTION_COLUMNS`、CREATE、MIGRATE SQL 的 `basePath TEXT` 改为 `rootPath TEXT`。
- `SchemaVersion`：本地 schema 6 → 7。
- `NightSeaDatabase`：`from < 7` 先检查 `nasconnections` 列；存在 basePath 且缺 rootPath 时执行 `ALTER TABLE nasconnections RENAME COLUMN basePath TO rootPath`，失败则跳过重建并保持旧表；随后按 canonical 列 `rebuildTablePreservingRows`（protocol webdav、password NULL、hasPassword 0），行数变化失败。
- `sync_schema.json`：version 18 → 19；`nasconnections` 的 deviceSyncFields/fields 改为 rootPath。
- 删除仍为物理 `deleteSync`，未增加 tombstone/deletedAt/soft delete；`username` 未改。
- 测试更新：SchemaSql、SchemaMigration（旧 basePath 非 canonical + 重命名后的 rootPath 复制计划）、WebDavPath、WebDavDedup、WebDavImportRules、OnlinePlayback、NasLibraryAdapter、WebDavConnectionSync。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（16 warning / 1 suggestion，均为既有项；本次文件无新增问题）。
- 单测：`hvigorw ... test` BUILD SUCCESSFUL；`test_result.txt`：439 run / 0 failure / 0 error / 439 pass；`schema_sql`、`schema_migration`、`webdav_connection_sync`、`webdav_import_rules`、`web_dav_path`、`online_playback`、`nas_library_adapter` 全部通过。
- `sync_schema.json` 解析确认：version=19，`nasconnections` 12 字段 / 12 同步字段，顺序为 `id,name,protocol,host,port,rootPath,username,useTls,allowSelfSigned,password,hasPassword,updatedAt`。
- 代码中 `connection.basePath` 已清零；仅 `NightSeaDatabase` 迁移 SQL 和 `WebDavPath.hrefToRemotePath` 的 URL path 局部变量保留 `basePath`。

### 待人工验收

1. 旧 v6 开发库启动：`basePath` 值迁移到 `rootPath`，连接列表仍显示原 host/rootPath，浏览不报错。
2. 新建/编辑连接：路径输入、预览 URL、保存后重新打开均使用 rootPath。
3. NAS 浏览/下载/去重/在线播放：URL 与稳定文件键行为不变。
4. 连接列表/表单密码状态与协议字段无回归。
5. 删除连接：仍为物理删除，另一设备同步后列表消失，无墓碑/残留。
6. 云表：`nasconnections.rootPath`，无 basePath 列；`username` 不变。

## 最新 UI 调整：端口输入不预填默认 80/443

### 实现

- `WebDavConnectionFormView.resetFromConnection()`：保存端口等于当前协议默认端口（或无效/0）时 `portText=''`；仅自定义有效端口显示数字。
- `HttpToggleRow`：端口为空或等于旧协议默认端口时切换后保持 `portText=''`，不再写入新默认数字；自定义端口保持不变。
- `previewUrl()` 和 `effectivePort()` 未改：空白输入仍按当前协议解析 80/443，保存时仍持久化显式默认端口。
- base 资源 `webdav_port_placeholder` 改为「留空使用默认端口」；en_US 改为「Leave blank for default」，不再包含 80/443。
- 未改模型端口语义、表单布局、其他文件或未跟踪文件。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（16 warning / 1 suggestion，均为既有项）。
- 单测：`hvigorw ... test` BUILD SUCCESSFUL；`test_result.txt`：439 run / 0 failure / 0 error / 439 pass。

### 待人工验收

1. 新增 HTTP/HTTPS 连接：端口输入框为空，占位为「留空使用默认端口 / Leave blank for default」；预览分别显示 `:80` / `:443`。
2. 编辑已保存默认端口连接：输入框为空；保存后仍为显式 80/443。
3. 编辑自定义端口连接：输入框显示自定义数字，切换 HTTP/HTTPS 后保持不变。
4. 切换协议时输入为空或旧默认端口：输入框保持空白，预览跟随新默认端口；保存结果正确。

## 最新功能：强制同步上传 NAS 连接

### 实现

- `WebDavConnectionStore.forceUpload()`：事务内按 id 删除并重写全部本机 `nasconnections` 行，统一刷新 `updatedAt`；复用 `connectionRowValues()`，仍不写 `password`。
- `WebDavConnectionRepository.forceUpload()` / `WebDavImportController.forceUploadConnections()`：只负责重写本地行，不单独触发同步。
- `PlaylistHost` / `PlayerHostContext` 新增 `forceUploadNasConnections`，由 `PlayerHosts` 映射到 `PlayerViewModel`，最终调用 `webdavImporter.forceUploadConnections()`。
- `PlaylistController.forceUploadLocalData()`：先重写 NAS 行，把 `nasCount` 计入空数据判断与返回值；最后 `syncNow` 的表列表加入 `nasconnections`，与歌单/成员/歌曲信息在同一次同步中上传。
- 新增 `ForceSyncTables.forceUploadTables()` 纯函数统一维护强制同步表列表，并新增 `ForceSyncTables.test.ets` 断言包含 `nasconnections`。
- 未修改正常保存/删除 NAS 的定向同步，未改“立即同步”，未改密码仅本机保存的策略；不删除云端独有的 NAS 行。
- 已知坑：本 SDK 的 `beginTransaction` / `commit` / `insertSync` 为同步 API，事务内改用同步写，避免 lint `await-thenable`。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（16 warning / 1 suggestion，均为既有项）。
- `node scripts/check-v1-v2.mjs --check`：345 files / 0 violation。
- `node scripts/check-invalidation.mjs`：345 files / 0 violation。
- `node scripts/check-silent-catch.mjs --check`：91/91 marked，0 unmarked。
- 单测：`hvigorw ... test` BUILD SUCCESSFUL；`test_result.txt`：440 run / 0 failure / 0 error / 440 pass；新增 `force_sync_tables` 用例通过。
- 当前 `devecocli` 1.3.0-stable 无 `check arkts` 子命令（仅 `compat` / `lint`），以 build + lint 为准。

### 待人工验收

1. 两台设备同华为账号、开启云同步：A 本机有 NAS 连接，触发“强制同步”，同步进度应包含“NAS 连接”，B 同步后收到连接元数据。
2. 云端 `nasconnections.password` 仍为 NULL，仅 `hasPassword` 标记同步；B 显示密码未同步，需要重新输入密码。
3. 回归：正常保存/删除 NAS 连接、设置页“立即同步”、歌单/歌单歌曲/歌曲信息强制上传行为不变。
4. 只有 NAS 连接、没有歌单/歌曲信息的账号：强制同步不应再提示“本机没有可同步的数据”。

## 最新验证：NAS 云同步真机双设备（2026-12-13）

### 结论

- 未发现 NAS 同步代码缺陷。测试开始时 Mate 80 Pro 未登录华为账号，设置页只有「登录华为账号」，没有云同步开关；该设备上新建的 NAS 连接只写本地，不会上云。登录并开启云同步后，本地已有连接可正常上传，另一台设备可拉取。
- 表单当前只要求服务器地址：名称留空会回落为 host，端口留空按 HTTP/HTTPS 默认 80/443，路径默认 `/`，无需测试连通即可保存。已用纯 IP `192.0.2.10` / `192.0.2.20` 验证。
- 测试结束状态：两台设备均安装 1.5.0（1000021）；Mate 80 Pro 已登录同一华为账号并开启云同步；测试 NAS 连接已删除，两端列表均为空。

### 真机测试矩阵

- `192.0.2.10` 仅填 IP 保存：本地列表显示 `192.0.2.10/ · 空密码`；日志 `table nasconnections synced`，`cloud sync finished: 1/1 tables=1`。
- Phone 登录并开启云同步：全量同步拉取到该连接；此后 phone 修改 host 为 `192.0.2.110` 并保存本机密码，tablet 自动拉取后显示 `密码未同步`，证明 `hasPassword` 同步而密码值未上云。
- 正常同步后再次点击进入强制模式，确认后日志 `force upload result count=1`、`cloud sync finished: 1/1 tables=4`，覆盖 NAS 连接。
- tablet 删除连接：`nasconnections synced`，phone 自动拉取后列表变空。
- 云同步关闭时在 phone 新建 `192.0.2.20`，本地保留；重新开启云同步后全量同步 `1/1 tables=8`，tablet 自动拉取后显示该连接（约 46 秒后出现，手动下拉可立即刷新本地列表）。

### 证据

- `.ai/evidence/nas-phone-settings.png`、`nas-tablet-settings.png`：登录/云同步状态。
- `.ai/evidence/nas-tablet-form.png`：仅填写服务器地址的表单与预览。
- `.ai/evidence/nas-phone-login-prompt.png`、`nas-phone-sync-enabled.png`：phone 登录与开启云同步。
- `.ai/evidence/nas-tablet-force-sync.png`：强制同步后状态。
- `.ai/evidence/nas-phone-final-empty.png`、`nas-tablet-final-empty.png`：清理后两端空列表。

### 注意

- tablet 的自动拉取可能延迟约 45 秒；下拉 NAS 列表可立即从本地库刷新，不代表同步失败。
- 未修改任何业务代码、schema、权限或 UI；本次仅为真机验证。

## 最新功能：NAS 标签自动显隐与推拉动画

### 实现

- 根因：`animateTo` 只包住 `displayOrder` 数组替换时，List 不会插值已有标签项的位置；实际只有 NAS 自身转场，后续标签仍瞬移。
- `entry/src/main/ets/common/Timing.ets`：`NAS_TAB_ANIM_MS = 260`。
- `entry/src/main/ets/components/library/LibraryTabs.ets`：
  - 改为显式动画 NAS 的 `ListItem.width` 和左右 margin：出现时从 0 展开，消失时收缩到 0 后再从 `displayOrder` 移除，后续标签由 List 布局自然推开/回拉。
  - 新增 `nasTabWidth` / `nasItemMargin`、`nasTabFullWidth`、`nasTargetVisible`、`nasAnimToken`、`nasAppearTimer`。
  - `measureNasTabWidth()` 通过 `getUIContext().getMeasureUtils().measureText()` 测量 NAS 文案，再用 `px2vp()` 转 vp；包含左右 `TAB_ITEM_HORIZONTAL_PADDING`。
  - 首次出现先以 0 宽/0 margin 渲染，下一帧再 `animateTo` 到完整宽度；消失动画 `onFinish` 才移除，支持收缩中重新出现/展开中删除的令牌保护。
  - NAS 的 `ListItem` 使用固定宽度、`constraintSize({ minWidth: 0 })`，内部 Row 使用 `clip(true)` 防止 0 宽时 Text 溢出；收缩期间 NAS 点击被忽略。
- `nasTabVisibilityChanged()` 与 `LibraryTabs.test.ets` 的 `detects_nas_visibility_change_only` 用例保留；当前 UI 逻辑直接比较 `nasTargetVisible`。
- 云同步显隐链路仍为：`PlayerViewModel.nasConnectionsSeq` + `Index` 的 `@Monitor` + `refreshNasTabsAfterConnectionsChanged()`。
- `Index.handleNasTabsVisibilityChanged()` 保留 `syncTabsIndexForCurrentMode()`，避免标签数量减少后 Tabs 按旧下标回落。

### 验证

- 最新 ListItem 宽度版本：`devecocli build` BUILD SUCCESSFUL。
- 该版本之前：lint 0 error；V1/V2、失效层、静默 catch 门禁 0 violation；单测 441 run / 0 failure / 0 error。
- 最新 ListItem 宽度改动后未复跑 lint/门禁/单测。
- 已安装最新构建到 Mate 80 Pro 与 MatePad Pro；按用户要求已取消真机动画测试，推拉效果仍需人工确认。

### 待验证

1. NAS 在末尾：新增/删除时 NAS 自身宽度展开/收起自然，不抖动。
2. NAS 拖到中间/首位：删除时后续标签连续向左回拉，新增时连续向右推开；不得瞬移/重叠/裁切。
3. 动画期间当前分类页不跳转；NAS 页删除最后一条时退回最近非 NAS 标签。
4. 快速连续新增/删除后标签数量、顺序正确；拖拽重排不受影响。

## 最新调整：强制上传窗口改为 3 秒

### 实现

- `entry/src/main/ets/common/Timing.ets`：`FORCE_SYNC_ARM_MS` 从 10000 改为 3000，注释更新为成功/失败共用。
- `entry/src/main/ets/pages/SettingsCloudController.ets`：
  - `armSyncFailure()` 在设置 `syncFailed` / `forceUploadArmed` 后启动 3 秒定时器，到期调用 `clearSyncFailure()`，同时清除失败态和强制入口。
  - `armForceUpload()` 仍使用同一常量，普通同步成功后 3 秒恢复「立即同步」。
  - 强制上传成功或 `count === 0` 立即清除；强制上传失败再次调用 `armSyncFailure()`，重新计 3 秒。
- 关闭设置/关闭云同步仍会取消定时器；设置页重新打开且失败快照仍可强制时，会重新开始 3 秒窗口。

### 验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（16 warning / 1 suggestion，均为既有项）。
- 未跑单测和真机计时验证；3 秒窗口需人工确认。

## 最新调整：NAS 空态文案与图标

### 实现

- `entry/src/main/resources/base/element/string.json`：
  - `webdav_empty_connections`：`还没有 WebDAV 连接` → `还没有NAS连接`。
  - `import_from_webdav` / `webdav_title`：`新增 WebDAV 连接` → `新增NAS连接（WebDAV）`。
- `entry/src/main/resources/en_US/element/string.json`：
  - 同步改为 `No NAS connections yet` / `Add NAS Connection (WebDAV)`。
- `WebDavConnectionListView.ets:135`、`LibraryRootView.ets:220`：NAS 空态图标由 `cloud` 改为 `externaldrive-3`。
- `webdav_add_connection`（「添加连接」）未改，避免按钮和表单标题被拉长。

### 验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- 旧文案残留检查：目标三处已无 `还没有 WebDAV 连接` / `新增 WebDAV 连接`。
- 按用户要求取消后续测试；未安装、未做真机长文案布局确认。

## 最新调整：NAS 连接管理下拉触发云端同步

### 实现

- `WebDavConnectionRepository`：
  - 新增 `WebDavCloudPullResult` 和 `pullFromCloud(context)`。
  - 检查云同步开启、`nasconnections` 表已注册后，调用
    `syncTablesNowAndWait(context, [nasconnections], 30000, SYNC_MODE_CLOUD_FIRST)`。
  - 云同步关闭返回 DISABLED；未就绪/超时/异常返回 FAILED。
- `WebDavImportController`：
  - 新增 `pullFromCloud()`；同步后调用 `refreshConnections()`。
  - 关闭提示 `cloud_sync_disabled`，失败提示 `cloud_sync_incomplete`。
- `WebDavConnectionListView`：
  - 下拉 `refresh()` 改为 `await controller.pullFromCloud()`。
  - 结束后仍保留 `REFRESH_INDICATOR_MIN_MS=50ms` 再关闭刷新态，修复首项停在靠下位置。
  - `aboutToDisappear` 清理刷新定时器。
- 同时保留上一轮 `protocolConfig` 列、schema 20 和本地 schema 8 改动，未回退。

### 验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（仅既有 warning/suggestion）。
- V1/V2、失效层、静默 catch、schema 同步门禁全部通过（schema 8 表 aligned）。
- 单测：441 run / 0 failure / 0 error / 441 pass。
- 未安装真机验证；`protocolConfig` 需要先在 AGC 把云 `nasconnections` 更新到 schema 20，否则云同步/下拉会返回 FAILED。

## 最新调整：设置页 NAS 连接数摘要

### 实现

- `SettingsSections.StorageSection` 新增 `nasSummary()`，读取
  `vm.nasImporter.connections.length`。
- “NAS连接管理”行由纯箭头改为 `TEXT_CHEVRON`：
  - 0 条：`无连接`；
  - 1 条及以上：`%d 个连接`。
- 同步更新无障碍朗读文本：`NAS连接管理，无连接` / `NAS连接管理，N 个连接`。
- 新增资源：
  - `nas_no_connection`：`无连接` / `No connections`。
  - plural `nas_connection_count`：`%d 个连接` / `%d connection(s)`。

### 验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（新增 1 个既有类 warning，无 error）。
- V1/V2、失效层、静默 catch、schema 门禁全部通过。
- 未安装真机做 0/1/N 条视觉确认。

## 最新调整：NAS 连接与歌曲下载/云同步徽标

### 实现

- 新增 `components/DownloadBadge.ets`：`sys.symbol.download` + accent 圆形徽标，无障碍文案 `nas_downloading`。
- 新增中英文 `nas_downloading`：`NAS 下载中` / `Downloading from NAS`。
- `CloudLibraryController.nasConnectionCloudBadgeState()`：
  - 未登录或云同步关闭 -> HIDDEN；
  - 同步中/未初始化/歌曲状态未就绪 -> LOADING（cloud-syncing）；
  - FAILED -> NOT_UPLOADED；其余 -> UPLOADED。
- `WebDavImportController.isConnectionDownloading()`：当前 `activeConnectionId` 且 phase 为 DOWNLOADING/IMPORTING，或仍有当前路径/排队/导入路径时返回 true。
- `CollectionRow` / `CollectionCard`：
  - 新增 `nasDownloading`；连接图标右下角 `DownloadBadge` 优先，否则 `CloudStateBadge`。
  - `CollectionRow` 的 `iconName` 分支改为 Stack 包裹原圆形图标。
- `SongRow` / `SongCard`：NAS 来源徽标在下载进度/排队/导入时切换为 `DownloadBadge`，结束后恢复 `NasBadge`；完成态不切换。
- `SongListView.GroupItem`：NAS 连接组传入连接级云状态和下载状态；非 NAS 组保持 HIDDEN。
- 未改 schema、云同步表结构、下载逻辑。

### 验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均非 error）。
- V1/V2（346 files）、失效层（346）、静默 catch（91/91）、schema（8 表 aligned）全部通过。
- 单测：441 run / 0 failure / 0 error / 441 pass。
- 未做真机视觉验证（连接行云状态/下载切换需登录并开启云同步）。

## 最新调整：操作按钮改为按下缩放、松手回弹

### 实现

- `PlayAllHeader.ets`：全选/排序删除点击后“变暗再恢复”的缩放，改为 `onPressDown` 缩到 0.9、`onPressUp` 回到 1；保留来源筛选动画、管理系统切换和排序方向翻转；删除 `sortAnimToken` / `selectAllAnimToken` 与两个点击动画方法。
- `library/MiniPlayer.ets`：迷你播放器播放列表按钮新增 `queueScale` 与按下/松手动画（90ms/150ms，0.9）。
- `PlayControls.ets`：播放页/歌词页共用的播放列表按钮新增同样的按下/松手动画（复用 `NAV_*` 常量）。
- `PlayerTopBar.ets`：确认右上角「更多」原本就是 `onPressDown`/`onPressUp` 缩放，未改动。

### 验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均非 error）。
- V1/V2（346 files）、失效层（346）、静默 catch（91/91）全部通过。
- 单测：441 run / 0 failure / 0 error / 441 pass。
- 未做真机视觉验证；待人工确认：全选/排序、迷你播放器队列、播放/歌词页队列按钮均为按下缩小、松手回弹。

## 最新任务：NAS 认证失败就地登录（已完成，待人工验收）

### 实现

- `WebDavImportController`：新增 `authPromptVisible/ConnectionName/Username/Error/Busy` 与 `authPromptConnection`；`connectAndBrowse()` 在 `browseOnly=true` 且错误为 `AUTH` 时改为弹出登录框，不再打开完整编辑表单或额外弹错误 Toast。
- `submitAuthPrompt()`：校验用户名/密码非空，经 `WebDavConnectionRepository.save()` 更新用户名并只把密码写入本机 AssetStore；刷新密码状态，按 id 取保存后的连接并重试 `connectAndBrowse()`；重试仍 AUTH 会再次弹框。
- `cancelAuthPrompt()`：取消/返回只关闭登录框；`open()`/`cancel()` 清理登录框，`closeBrowse()` 不清理，避免 NAS 打开失败后的 `.then()` 误关。
- 新增 `pages/index/sheets/webdav/WebDavLoginPrompt.ets`：全屏遮罩 + 居中卡片，预填连接名/用户名、密码留空，Login/Cancel、键盘避让与无障碍标签。
- `Index.ets`：根层按 `authPromptVisible` 叠加登录框（zIndex 11），`onBackPress()` 优先关闭登录框。
- 中英文新增 `webdav_login_title` / `webdav_login_message` / `webdav_login_required` / `webdav_login_action`。
- 未改设置页导入面板（`browseOnly=false`）的认证失败行为。

### 验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均为既有项）。
- V1/V2（347 files）、失效层（347）、静默 catch（92/92）全部通过。
- 单测：441 run / 0 failure / 0 error / 441 pass。
- 未做设备/UI 验证；待人工确认：NAS 连接密码错误 → 登录框；输入正确后保存并重试连接；取消不重试；再次输错仍弹框且用户名保留新值。

## 最新修复：NAS 登录框输入失焦与信息布局（已完成，待人工验收）

### 实现

- 登录框从 `Index.RootContent` 的条件叠加层改为根 Stack 的 `bindContentCover` 系统模态；移除 `keyboardHeight` 参数与卡片 `translate`，键盘变化不再重排浮层，用户名/密码输入框可正常聚焦并弹出键盘。
- `WebDavLoginPrompt`：标题「需要登录」与连接 host 同一行（左标题、右 host，单行省略），说明文案独占下一行；用户名/密码改为「左侧内联标签 + 透明 TextInput」单容器，保留错误提示、取消/登录按钮和 busy spinner；两个输入框显式 `focusable(true)` / `enableKeyboardOnFocus(true)`。
- `submitAuthPrompt()` 重试期间不再先关闭登录框：保存用户名/本地密码后直接 `connectAndBrowse()`；仅当进入 `BROWSE` 且活动连接匹配时关闭并返回 true，否则保留登录框并按 `errorKind` 显示认证/连接失败文案。
- `Index` 新增 `enterNasBrowseAfterConnect()` 与 `@Monitor('vm.nasImporter.view')`：登录重试成功后由视图切换补做 NAS 二级页入场；`openNasConnection()` 与登录重试共用去重守卫 `nasBrowseEntryHandledId`；`clearNasDetailKey()` 重置守卫。
- 为让嵌套 `@Monitor` 路径成立，`PlayerViewModel.nasImporter` 增加 `@Trace`（引用只读不变）。
- 未改密码持久化语义（密码仅本机 AssetStore，`hasPassword` 同步），未改 schema。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL。
- `devecocli check lint --incremental`：0 error（既有 warning/suggestion）。
- V1/V2、失效层、静默 catch 门禁：347 files，0 violation / 0 unmarked。
- 单测：441 run / 0 failure / 0 error / 441 pass。

### 待人工验收

- NAS 连接密码错误弹出登录框；点用户名/密码可聚焦、键盘弹出、连续输入不丢焦点。
- 标题与 host 同行（host 过长省略），说明与错误各自成行；标签在输入框内。
- 提交后 spinner 保持到重试结束；密码仍错时登录框不消失并显示「用户名或密码错误」；成功后直接进入 NAS 二级页。
- 返回手势/取消可关闭登录框；关闭后再次点连接仍能重新弹出。




## 修复：NAS 登录框整层吞触摸（已完成，自动验证通过）

### 原因

- `WebDavLoginPrompt` 在根 Stack 与全屏遮罩 Column 上同时写了 `.hitTestBehavior(HitTestMode.Block)`；`Block` 会连同子节点一起屏蔽命中测试，导致卡片与 `TextInput` 收不到触摸，键盘无法聚焦。

### 实现

- 两处 `HitTestMode.Block` 改为 `HitTestMode.Default`（节点自身可命中、子节点可命中、遮挡后方兄弟节点），保留遮罩的模态屏障语义。
- 未改布局（卡片仍是 Stack 最后一个子节点、`86%` 宽 + `maxWidth` 380、`Alignment.Center`）与控制器逻辑。

### 自动验证

- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：Files checked 9 / Issues 18（0 error，均为既有 warning/suggestion），本次改动文件无告警。

### 待人工验收

- NAS 登录框：用户名/密码可聚焦、键盘弹出、连续输入不丢焦点；Cancel/Login 有点击反馈；遮罩仍拦截底层页面点击。

## 修复：NAS 登录框被键盘遮挡（已完成，自动验证通过）

- 重新向 `WebDavLoginPrompt` 传入 `Index.keyboardHeight`，根 Stack 增加 `.padding({ bottom: keyboardHeight })`。
- 键盘弹出时内容区底部收缩，居中的登录卡片自动上移；不再给卡片加 `translate`，避免与输入焦点/键盘动画叠加。
- `devecocli build`：BUILD SUCCESSFUL（exit 0）。
- `devecocli check lint --incremental`：0 error（17 warning / 1 suggestion，均既有）。
- 待人工验收：手机上聚焦用户名/密码后，卡片与按钮保持在键盘上方；小屏下卡片不被截断。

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
- 待人工验收：编辑已保存密码的连接，密码框下方不再出现「本机已保存密码；留空保留」；空密码/密码未同步提示仍正常；保存/测试/取消连接行为不变。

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
