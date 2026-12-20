# NightSea 性能、冗余与复用审计

> 基线：`master @ c96abdd`（`docs: record random shuffle start`）
> 扫描范围：`entry/src/main/ets`（pages / components / viewmodel / service / common / pages/index 控制器 / sheets / settings；widget 仅作代表项）
> 方式：静态代码审查（调用链、复杂度、触发频率分析），未做真机或模拟器 Profiler 采集。行号基于上述基线，后续改动后可能漂移。
> 性质：本报告只记录发现与建议，**本次未修改任何业务代码**。
> 命名更新（2026-12-20 全代码库命名清理）：本文以下为历史审计记录，部分文件/类名已重命名（例如 `service/cache/`→`service/storage/`、`viewmodel/OnlinePlaybackQueue.ets`→`viewmodel/NasPlaybackQueue.ets`、`LoudnessTagService`→`AudioTagService`、`AudioMetadataWriter`→`AvSessionMetadataWriter`、`SongSaveService`→`SongExportService`、`CreatePlaylistSheet.ets`→`PlaylistNameSheet.ets`、`service/webdav/`→`service/nas/` 且 `WebDavClient`→`NasClient` 等；完整旧→新映射与保留值见 `docs/naming-compatibility.md`）。行号基于 master 基线，已漂移。
> 相关文档：`docs/god-object-audit.md`（对象体量与职责拆分）、`refactor/ARCHITECTURE-RULES.md`（V2 状态与派生约束）。

## 摘要

- **运行效率**：高优先级 10 组（P-1～P-10）、中优先级 6 组（P-11～P-16）、中低优先级归并清单 1 组（P-17，含 10 项）。
- **冗余代码与重复实现**：11 组（R-1～R-11）。
- **可复用函数/方法/模块**：8 组（U-1～U-8）。
- **未使用代码与可收窄导出**：2 组（D-1 8 个零调用 public 方法；D-2 内部化/收窄候选）。
- **最值得先做的 5 项**：
  1. 收敛列表派生、滚动回调改读数据源（P-1～P-4）：滚动/切换标签/构建期反复触发全库 filter/group/sort，是收益最大的主线程热点。
  2. 批量收藏/屏蔽改为批量写库与一次云同步（P-5）：当前存在 O(n²) 查找、逐首事务与逐首云端队列写放大。
  3. 云封面推送先判断未变更再处理，来源索引改 Map（P-6）：避免每次 `saveSongs` 触发全库同步读盘、解码与 PNG 重编码。
  4. 清理桌面卡片/歌词索引/封面路径的主线程同步 IO 与落盘放大（P-7、P-8、P-9）：播放期与启动期持续开销。
  5. 工具函数去重与现有模块复用（R-1～R-8、U-1～U-5）：低风险，减少后续修改的性能陷阱与维护成本。

**已知已完成、不计入本次新问题的优化**：SongRow 快速滚动优化（CoverArt 默认封面同步、PlayingBadge 延迟建层、Icon 改 SymbolGlyph）、定位 `planLocateScroll` 预跳转、CoverCachePool `oldestKey` O(1)、随机播放顺序/随机起始修复。仅在发现其残留问题时才在下方提及（如 P-13、P-15）。

### 约束与口径

- 所有优化建议必须遵守 `refactor/ARCHITECTURE-RULES.md`：组件内派生不写缓存、**不新增字符串缓存键**；派生不得依赖 `positionMs`；**歌曲列表派生不得依赖 `coverVersion`**（分组列表可以）；初始化时序安全优先，不滥用 `@Computed`；`@ObservedV2` 单例惰性创建；派生只读不写状态。
- 新增代码遵守 ArkTS 严格模式：不使用 `any`/`unknown`/`as`、对象字面量当类型、动态属性；纯逻辑配 hypium 单测。
- `$r('app.string.xxx')` 需要字面量，涉及 WebDAV 错误文案映射的建议不假设可动态拼接资源。
- 报告中的性能根因与收益来自静态分析与调用频率判断，**标注“待实测确认”的条目需真机 Profiler/日志验证**。

---

## 1. 运行效率问题

### 优先级总表

| ID | 级别 | 问题 | 主要位置 | 建议切片 |
|---|---|---|---|---|
| P-1 | 高 | 滚动可见范围回调每次重建全库分组/字母索引 | `pages/index/IndexScrollController.ets`、`IndexListPresenter.ets`、`common/library/LibraryData.ets` | Slice 3 |
| P-2 | 高 | 渲染期多个 Host 回调重复全库派生 | `pages/index/components/LibraryPageView.ets`、`IndexAssembly.ets`、`GridMetrics.ets`、`IndexListPresenter.ets` | Slice 3 |
| P-3 | 高 | 歌单摘要按行重建全量 Map | `pages/index/components/PlaylistsView.ets`、`IndexDetailPresenter.ets` | Slice 3 |
| P-4 | 高 | 二级页详情派生被多次全量重算、字母索引无缓存 | `pages/index/IndexDetailPresenter.ets`、`IndexScrollController.ets` | Slice 3 |
| P-5 | 高 | 批量收藏/屏蔽 O(n²) + 逐首写库与云同步 | `pages/index/SelectionActionController.ets`、`PlaylistController.ets`、`BlocklistController.ets` | Slice 2 |
| P-6 | 高 | 云封面推送全库扫描，跳过判断晚于同步读盘/重编码 | `CloudCoverController.ets`、`CoverMetadataStore.ets`、`CoverFileStore.ets` | Slice 4 |
| P-7 | 高 | 播放统计/元数据与进度落盘写放大 | `PlayStatsController.ets`、`CloudLibraryController.ets`、`PlaybackProgressController.ets`、`PreferencesStore.ets` | Slice 4 |
| P-8 | 高 | 主线程同步文件 IO 与全量索引重写 | `FormCardService.ets`、`LyricsCacheStore.ets`、`CoverFileStore.ets`、`CoverController.ets` | Slice 4 |
| P-9 | 高 | 排序比较器重复计算 + 每次播放触发全库重排 | `common/SongSorting.ets`、`IndexDetailPresenter.ets`、`StatsSortScheduler.ets`、`PlayerViewModel.ets` | Slice 4 |
| P-10 | 高 | 搜索逐首归一化与拼音缓存全清抖动 | `common/library/LibraryData.ets`、`common/PinyinHelper.ets` | Slice 3 |
| P-11 | 中 | O(n²) 删除与过滤 | `common/SongRemovalMath.ets`、`PlaylistController.ets`、`BlocklistController.ets` | Slice 2 |
| P-12 | 中 | 歌词页 `ForEach` 全量创建 + 每行依赖 `currentLyricIndex` | `pages/LyricsPage.ets`、`PlayerStageView.ets` | Slice 5 |
| P-13 | 中 | `LazyForEach` key 不稳定（含 index/coverVersion/layoutEpoch） | `CategoryDetailView.ets`、`GroupSongsSheet.ets`、`LyricsApplySheet.ets`、`LibraryPageView.ets` 等 | Slice 5 |
| P-14 | 中 | 行组件依赖全局 `@Trace` 与线性查找 | `SongListView.ets`、`CategoryDetailView.ets`、`SongEntryView.ets`、`PlayerViewModel.ets` | Slice 5 |
| P-15 | 中 | CoverArt 版本监听重复排程、分组/歌单行未延迟加载 | `components/CoverArt.ets`、`CollectionRow.ets`、`CollectionCard.ets` | Slice 5 |
| P-16 | 中 | 共享封面 morph 每帧触发整页重算与每帧改布局尺寸 | `pages/Index.ets`、`RootOverlayView.ets` | Slice 5 |
| P-17 | 中低 | 其他反复派生/线性扫描/渲染开销（归并清单） | 见 1.17 | Slice 3/4/5 |

### 1.1 P-1 滚动可见范围回调每次重建全库分组/字母索引

- **位置**：
  - `entry/src/main/ets/pages/index/IndexScrollController.ets:102-114`（`indexLetters`）、`:150-177`（`onRootVisibleRange`）、`:179-196`（`onGridScrollIndex`）、`:198-222`（`onPlaylistScrollIndex`）
  - `entry/src/main/ets/pages/index/IndexListPresenter.ets:61-70`（`buildGroups`）、`:112-134`（`indexLetters`）
  - `entry/src/main/ets/common/library/LibraryData.ets:18-35`（`filterSongs`/`matchesSongQuery`）、`:83-138`（`groupSongs`）
- **触发/频率**：列表滚动 `onScrollIndex/onVisibleRange` 每次可见范围变化；歌手/专辑/文件夹/NAS 根页始终命中；歌单页滚动命中 `visiblePlaylists()/indexLetters(PLAYLISTS)`；歌曲页按歌名排序时命中 `indexLetters(SONGS)`。快速滑动期间高频触发。
- **证据**：
  - `IndexScrollController.indexLetters()` 先完整调用 `this.listPresenter.indexLetters(mode)` 计算新数组，再 `sameStringArray(prev, next)` 决定是否复用引用；计算本身没有短路。
  - `onRootVisibleRange` 仅为取 `groups.length` 与 `groups[visibleFirst].title/key`，每次滚动无条件调用 `this.listPresenter.buildGroups(mode)`。
  - `onPlaylistScrollIndex` 每次滚动调用 `visiblePlaylists()`（全歌单过滤+排序）与 `indexLetters(PLAYLISTS)`。
  - `buildGroups` → `filteredSongs`（`filterSongs` 每次新建 blocked `Set`，逐首 `matchesSongQuery` → `PinyinHelper.matches` 三字段）→ `groupSongs`（逐首首字母/拼音、`firstCoverPath`、`sortGroups`）。
- **根因/影响**：滚动回调执行了完整渲染派生而非读取已同步的数据源；大曲库时每次滚动产生多轮 O(N)/O(N log N) 分配与字符串处理，占用主线程，容易造成掉帧。
- **建议方向**：滚动回调改读 `groupSource/songsSource` 已同步条目（或组件已持有的 `letters` 参数）来判断当前字母；`indexLetters` 在内容未变时真正跳过重算（而非算完再比较）；渲染所需的派生在一次 build 内只算一份（见 P-2）。若需记忆化，只能放在初始化完成后的 `@ObservedV2` 状态层按 `@Trace` 版本字段失效，不新增字符串缓存键；不得依赖 `positionMs`/歌曲页 `coverVersion`。**待实测确认**：真机快速滚动的帧耗时收益。

### 1.2 P-2 渲染期多个 Host 回调重复全库派生

- **位置**：
  - `entry/src/main/ets/pages/index/components/LibraryPageView.ets:156-188`（`ActionRow`）、`:258-281`（详情页参数）
  - `entry/src/main/ets/pages/index/IndexAssembly.ets:412-419`（`actionRowPlayAllCount`）、`:441-445,998`（`playlistSummary`）、`:972-1000`（root host 回调）、`:1125-1131`（actionRow host）、`:1183-1200`（page host 详情 getter）
  - `entry/src/main/ets/pages/index/components/LibraryRootView.ets:277,288,302`（空态判定调用 host）
  - `entry/src/main/ets/pages/index/IndexListPresenter.ets:136-172`（`playAllSongsForView`/`playAllCountForView`）
  - `entry/src/main/ets/pages/index/GridMetrics.ets:36-42,62-85,96-101`
- **触发/频率**：`LibraryPageView`/`LibraryRootView`/`CategoryDetailView` 每次重建都会求值这些 host 回调（切标签、滚动字母更新、选中项/管理模式变化、云端角标或封面版本变化、搜索/排序等）。
- **证据**：
  - `ActionRow()` 中 `actionRowHost.playAllText()` 调用两次（159-160），`playAllDisabled()` 再次经 `actionRowPlayAllCount()` 求值；`allSelected()` 也会遍历可选项。
  - `playAllCountForView()` 直接返回 `playAllSongsForView().length`，仅为得到数量而构造完整歌曲数组（歌单模式还会遍历所有歌单去重）。
  - `GridMetrics.rightPadding` 与 `cardIndexGap` 都调用 `host.hasIndexLetters(mode)`（→ `IndexScrollController.indexLetters` → 全库分组）；`gridColumns/gridCardWidth/collectionAvailableWidth/collectionCardWidth` 分别多次调用它们；`detailAvailableWidth` 又经 `detailPaddingRight` 触发详情索引计算。
  - `LibraryRootView` 的空态分支每次 build 调用 `hasLocalSongs()`、`filteredSongsEmpty(mode)`、`visibleSongsCount()`，各自全库扫描/过滤。
- **根因/影响**：派生函数被当成常量 getter 在多个渲染分支重复求值，没有“每次渲染只算一次”的收敛点，单次页面重建可能触发多次全库 filter/group/sort/拷贝。
- **建议方向**：每次渲染只求值一次并用 `@Builder` 参数或专用子组件下发（如先算一次 `playAllCount`，`playAllText/playAllDisabled` 共用该参数）；`playAllCountForView` 直接计数；空态判定收拢到只关心当前分支的叶子组件；`GridMetrics` 接收已算好的布尔值而非回调回查 presenter。遵守 `ARCHITECTURE-RULES.md`（不新增字符串缓存键；不把 `positionMs` 纳入派生）。

### 1.3 P-3 歌单摘要按行重建全量 Map

- **位置**：
  - `entry/src/main/ets/pages/index/components/PlaylistsView.ets:34-35`（`@Event getSummary`）、`:88-89,123-124`（列表/网格每行调用两次 `getSummary`）、`:158`（行 key）
  - `entry/src/main/ets/pages/index/IndexAssembly.ets:441-445,998`
  - `entry/src/main/ets/pages/index/IndexDetailPresenter.ets:171-188`（`playlistSummaries`）
- **触发/频率**：歌单根列表每次可见行构建/刷新；云端封面分批恢复、歌单/曲库/屏蔽变化时整批可见行触发。
- **证据**：每个可见 `LazyForEach` 行内 `this.getSummary(playlist)` 被调用两次（`countText` 与 `coverPath`）；`IndexAssembly.playlistSummary(playlist)` 每次都调用 `detailPresenter.playlistSummaries().get(playlist.id)`，而 `playlistSummaries()` 会遍历全部歌单，对每个歌单执行 `getPlaylistSongs` 与 `firstCoverPath` 并新建整张 `Map`。复杂度退化为“可见行数 × 全部歌单成员数”。
- **根因/影响**：把“全量摘要表”做成逐行 getter，并在每行重复构建；歌单多/成员多时页面构建成本成倍放大。
- **建议方向**：一次渲染只构建一次摘要结果并传给行（行接收 `count/coverPath` 原语或只调用一次 `getSummary`）；避免逐行触发全表派生。若后续需要记忆化，同样只在状态层按 `playlistVersion/libraryVersion/blockedIds/coverVersion` 版本失效。

### 1.4 P-4 二级页详情派生被多次全量重算、字母索引无缓存

- **位置**：
  - `entry/src/main/ets/pages/index/IndexDetailPresenter.ets:49-71`（`detailSongs`）、`:73-85`（计数/无来源判定）、`:88-97`（`detailIndexLetters`）、`:99-110`（`detailLetterFirstIndex`）
  - `entry/src/main/ets/pages/index/IndexScrollController.ets:117-126`（`detailIndexLetters`/`detailPaddingRight`）、`:134-145`（`jumpToDetailLetterNow`）
  - `entry/src/main/ets/pages/index/IndexAssembly.ets:1191-1200`
  - `entry/src/main/ets/pages/index/components/LibraryPageView.ets:258-281`
- **触发/频率**：打开/操作任意歌单、歌手、专辑、文件夹或 NAS 二级页；父层每次重渲染多次调用 `detailSongCount/detailHasSongsNoSource/detailLetters/detailPaddingRight`；点击字母索引每次跳转。
- **证据**：`detailSongs` 每次调用都会读取当前歌单/分组歌曲、搜索过滤、来源过滤并 `sortSongList` 全量排序拷贝；`detailSongCountForUi`、`detailHasSongsNoSourceForUi`、`detailIndexLetters`、`detailLetterFirstIndex` 各自再次调用它。`detailLetterFirstIndex` 每次重新执行 `computeDetailIndex(songs, ...)`，注释声称“首字母下标缓存”但实际无缓存。`IndexListPresenter` 的 `currentGroup` 路径还会先触发 `buildGroups` 全库分组。
- **根因/影响**：同一次渲染链路和每次字母跳转都重复全量分组/排序/拼音首字母计算；详情列表越大越明显。
- **建议方向**：一次渲染只计算一份详情数据（歌曲数组、计数、空态标志、字母表）并下发/复用；字母→下标按当前详情歌曲列表的引用/排序键缓存，仅列表变化时重算并复用于拖动跳转；`detailIndexLetters` 内容不变时复用同一数组引用（与 `IndexScrollController.indexLetters` 的复用策略一致）。避免在 `IndexScrollController` 中传 `displaySongs` 时仍走 presenter 全量重算的路径。

### 1.5 P-5 批量收藏/屏蔽 O(n²) + 逐首写库与云同步

- **位置**：
  - `entry/src/main/ets/pages/index/SelectionActionController.ets:56-68`（`like` 循环 `toggleFavorite`）、`:224-237`（`blockSelected` 循环 `blockSong`）
  - `entry/src/main/ets/viewmodel/controllers/PlaylistController.ets:164-173`（云合并在循环内 `upsertPlaylistMemberships([row])`）、`:195-277`（`rebuildPlaylistSongIds`）、`:457-493`（`addSongsToPlaylist`）、`:496-524`（`removeSongsFromPlaylist`）、`:526-551`（`removeIdsFromPlaylists`）、`:589-610`（`setPlaylistMembership`）
  - `entry/src/main/ets/viewmodel/controllers/BlocklistController.ets:123-136`（`saveBlockedStates`）、`:209-224`（`blockSong`）、`:286-303`（`rebuildBlockedStateIndex`）、`:343-357`（`updateBlockedState`）
- **触发/频率**：管理态“收藏/加入歌单/移出歌单/屏蔽”批量操作；云端歌单成员同步；删除歌曲后的歌单清理。选中数量 K 较大时线性放大为 O(K×N) 甚至 O(K²)。
- **证据**：
  - `like()` 对每个选中歌曲调用 `toggleFavorite` → `addSongsToPlaylist`/`removeSongsFromPlaylist`；每次加入/移除都会 `savePlaylists`、`pushPlaylistToCloud`（内部触发歌单云同步）并逐条 `setPlaylistMembership`。
  - `addSongsToPlaylist` 循环内 `playlist.songIds.indexOf(songIds[i])`；`removeSongsFromPlaylist` 用两次 `songIds.indexOf` 过滤（501、504）；`removeIdsFromPlaylists` 对每个歌单成员 `ids.indexOf`（531-537）；`rebuildPlaylistSongIds` 对每个歌单遍历全部 `playlistMembers` 再对每首歌线性找 `memberRow`（207-251）。
  - `setPlaylistMembership` 每次对单行 `upsertPlaylistMemberships([row])`、`markPlaylistMembershipPending(playlistId)`（复制 pending 集合与角标快照）并 `queuePlaylistMemberUpload(context, [row])`。
  - `blockSong` 每次 `concat` 数组、`rebuildSet()`（遍历全部 blockedIds）、`saveBlockedIds()`（全表删除+批量插入）、`updateBlockedState`（`rebuildBlockedStateIndex()` 扫描全部 blockedStates + `saveBlockedStates()` 全量 upsert 云端）。
- **根因/影响**：批量入口逐首复用单条路径；查找使用线性 `indexOf`；每次都触发全表重写与云端入队。批量收藏多首或屏蔽多首时明显卡顿、写放大并发起多轮同步。
- **建议方向**：所有批量入口先构造 `Set<string>` 去重/判断；`PlaylistController` 提供一次性的批量成员更新（`upsertPlaylistMemberships(rows)` 单事务，仓库层支持批量），循环结束后只 `savePlaylists` 一次、`pushPlaylistToCloud` 一次、只更新一次 pending 集合与一次 `queuePlaylistMemberUpload`；`BlocklistController` 提供 `blockSongs(ids: string[])`：一次合并集合/状态 Map、一次重建索引、一次保存与一次云端 upsert；`SelectionActionController` 聚合为批量调用。改造后需补充/扩展单测并验证收藏数、歌单顺序、徽标与队列切歌语义不变。

### 1.6 P-6 云封面推送全库扫描，跳过判断晚于同步读盘/解码/重编码

- **位置**：
  - `entry/src/main/ets/viewmodel/controllers/CloudCoverController.ets:202-256`（`buildCoverRows`）
  - `entry/src/main/ets/service/cache/CoverMetadataStore.ets:68-76`（`getSource` 线性扫描）、`:78-100`（`setSource` 线性扫描）
  - `entry/src/main/ets/service/cache/CoverFileStore.ets:41-46`（`resolveCoverPath` 每次 `fileExists`）、`:80-118`（`prepareCloudCoverFile`）
- **触发/频率**：已登录且开启云同步时，每次 `saveSongs`（封面补齐、排序、导入、删除、文件夹同步等）、封面补齐完成、登录/同步后、云音频操作都会调用 `pushSongCovers()`；内部无合并去抖。
- **证据**：
  - `buildCoverRows` 先全量 `queryCoverFiles()` 建 Map，然后遍历全部歌曲：第 231 行 `getCoverSource(song.id)` 每次线性扫描来源索引数组；第 235 行先调用 `prepareCloudCoverFile(song)`（88 行同步读封面字节、92 行 `decodeImageDataPng` 解码并重编码 PNG、写文件、`statSync`），直到 239-243 行才判断已有云端行是否 `cloudPath/sizeBytes` 未变可跳过。跳过判断发生在昂贵操作之后。
- **根因/影响**：每次推送对全库封面做同步文件读取 + 解码 + PNG 编码，且来源索引查询是 O(N×C)；云同步开启的大曲库会出现持续主线程 IO/CPU 抖动。**需实测确认**实际耗时与是否需迁出主线程。
- **建议方向**：`CoverMetadataStore` 用内存 `Map<string, CoverSourceEntry>` 维护索引（落盘仍保留数组/兼容格式）；`buildCoverRows` 先根据已有 `CoverFileRow`（`updatedAt/sizeBytes` 或来源）判断是否可跳过，只对新增/变更歌曲执行 `prepareCloudCoverFile`；处理结果可按 `song.id + coverPath + size + mtime` 复用；来源为 `cloud` 时保持现有跳过逻辑。将解码/PNG 编码迁 TaskPool 前需验证 `ImagePacker` 在该环境可用性，本报告标记为待验证。

### 1.7 P-7 播放统计/元数据与进度落盘写放大

- **位置**：
  - `entry/src/main/ets/viewmodel/controllers/PlayStatsController.ets:113-173`（`recordPlay`/`markRecent`/`save`）
  - `entry/src/main/ets/viewmodel/controllers/CloudLibraryController.ets:567-594`（`pushSongMeta` 5 秒去抖）、`:596-621`（`buildSongMetaRows` 全量构造）、`:863-888`（`pushSongMetaAsync`）
  - `entry/src/main/ets/viewmodel/controllers/PlaybackProgressController.ets:37-47`（`saveProgress`）、`:63-68`（`resetForSong` 每首触发 `markRecentPlay`）
  - `entry/src/main/ets/service/cache/PreferencesStore.ets:33-46`（每次 `put` 都 `putSync` + `flush()`）
- **触发/频率**：每次播放开始（`resetForSong → markRecent → persist → onSongMetaNeeded`）、播放到 75%（`recordPlay`）、`saveSongs` 监听也会触发 `pushSongMeta`；进度每 5 秒保存一次。
- **证据**：
  - `PlayStatsController` 每次统计写入后调用 `onSongMetaNeeded`，触发 `CloudLibraryController.pushSongMeta()`；去抖 5 秒后 `pushSongMetaAsync` 仍会 `querySongMeta()` 全表、`mergeCloudPlayCounts`、`querySongFiles()` 全表建 `audioKeys`、`buildSongMetaRows(songs)` 为全部歌曲构造行并过滤，再 `queueSongMetaUpload` 全量行。
  - `PlaybackProgressController.saveProgress` 每次写 `lastSongId` 与 `lastPosition` 两个 key，`PreferencesStore.put` 每个 key 单独 `putSync` + 异步 `flush()`，即每 5 秒两次落盘请求。
- **根因/影响**：一首歌的播放统计变化（通常只改一行 `playCount/lastPlayedAt`）被放大为全库查询、构造、过滤与上传队列；云端元数据差异与 owned keys 落盘也按全量执行，大曲库持续产生 CPU/IO/GC 开销。**需实测确认**。
- **建议方向**：统计控制器记录“脏歌曲 key/行”，元数据推送支持按 key 增量读取/比较/入队（`CloudSongMetaStore.applySongMeta` 可按传入 key 仅处理目标行）；`buildSongMetaRows` 缓存 `SongKey`/统计查询结果；owned keys 仅在集合增删时写而非播放计数变化时写；进度持久化仅写变化的位置并在暂停/切歌/退后台时写 `lastSongId`，或合并两次写入为一次 `flush`。

### 1.8 P-8 主线程同步文件 IO 与全量索引重写

- **位置**：
  - `entry/src/main/ets/service/FormCardService.ets:153-190`（`updateLyric`）、`:192-209`（`readFormIds`）、`:211-259`（`sync`）、`:310-339`（`readSnapshot`）、`:629-635`（`readText`）、`:637-660`（`writeText`）
  - `entry/src/main/ets/service/audio/PlaybackSessionBinder.ets:12,274-296`（`CARD_LYRIC_MIN_INTERVAL_MS=1000`，歌词变化最长每秒调 `updateLyric`）
  - `entry/src/main/ets/service/cache/LyricsCacheStore.ets:60-71`（`readTextSync`）、`:126-132,140-154`（`accessSync/statSync`）、`:157-173`（`touchUpdatedAt` 全量写索引）、`:435-477`（`readIndex`/`updateIndex` 全量 JSON）
  - `entry/src/main/ets/service/cache/CoverFileStore.ets:41-46` 与 `entry/src/main/ets/viewmodel/controllers/CoverController.ets:67-84`
- **触发/频率**：
  - 播放歌词且桌面歌词卡片启用时，`updateLyricLine` → `scheduleCardLyricSync` 最小间隔 1 秒触发 `updateLyric`：每次 `readSnapshot`（`readTextSync` + JSON.parse）→ `writeText`（同步 open/write/close/rename + JSON.stringify）→ `readFormIds`（再 `readTextSync` + JSON.parse）→ `readFormTypes`（第三次 `readTextSync` + JSON.parse）。
  - 每次保存/更新歌词缓存（在线命中、导入、云端恢复、侧车歌词）及 `touchUpdatedAt`（云端一致时只更新时间戳）都全量 `JSON.parse` + `JSON.stringify` 写 `lyricsIndex`，并触发 `PreferencesStore.put`。
  - 启动时 `CoverController.refreshMissingCovers` 与 `normalizeCoverPaths` 逐首 `resolveCoverPath` → `fileIo.accessSync`；下拉刷新/清缓存重复逐首探测。
- **根因/影响**：歌词行更新与封面路径校验在 UI 主线程做同步文件 IO 和全量 JSON 编解码，播放/启动期持续占用主线程；歌词/歌曲数量越多，索引读写成本越高。
- **建议方向**：`FormCardService` 在内存缓存 `CardSnapshot/formIds/formTypes`（首次懒加载，外部文件变更或跨进程时再读盘），`updateLyric` 只更新内存对象与 binding，快照落盘去抖/异步合并（保留卡片进程可见性语义）；`LyricsCacheStore` 用内存 `Map<string, LyricsCacheEntry>` 维护索引，`hasLyrics` 优先用内存状态，落盘合并/去抖；封面路径校验启动时可先信任 DB 记录并延迟异步批量校验，仅在展示/使用时修正。**需实测确认**是否影响卡片跨进程显示与强杀数据保留窗口。

### 1.9 P-9 排序比较器重复计算 + 每次播放触发全库重排

- **位置**：
  - `entry/src/main/ets/common/SongSorting.ets:5-56`（`compareSongsWith`）、`:59-64`（`sortSongsWith`）
  - `entry/src/main/ets/pages/index/IndexDetailPresenter.ets:123-146`（`sortPlaylistsForDisplay`）
  - `entry/src/main/ets/viewmodel/controllers/StatsSortScheduler.ets:6,31-44,72-80`
  - `entry/src/main/ets/viewmodel/PlayerViewModel.ets:2548-2554`（`applySort` 内 `rebuildSongIndex` 等；行号以 `applySort` 定义为准）
- **触发/频率**：`RECENT`/`PLAY_COUNT` 排序下列表构建/统计变更；默认歌单排序与二级页歌单排序；`RECENT` 排序且列表可见时，每次切歌 `markRecent` 后 1.2 秒触发一次 `applySort(false)` + `bumpLibraryVersion`。
- **证据**：
  - `compareSongsWith` 对 `RECENT`/`PLAY_COUNT` 每次比较调用两次 `statForSong(a/b)`（`PlayStatsController.get` → `SongKey.of(song)`），N log N 次比较导致大量重复 `trim/lowerCase`/字符串拼接（无 `contentHash` 的歌曲尤其）；`TITLE` 每次比较调用 `localeCompare('zh-Hans-CN')`。
  - `sortPlaylistsForDisplay` 比较器内每次调用 `I18n.displayPlaylistName` 与 `comparePinyinAsc`（内部查拼音缓存），未预计算排序键。
  - `StatsSortScheduler` 在 `statsSortApplies` 为真时对每次统计变化防抖 1.2 秒执行全库 `applySort(false)` 并 `bumpLibraryVersion()`，进而触发 Index 全量派生重建。
- **根因/影响**：比较器内重复计算稳定不变的字段；统计变化触发整库重排，与列表派生重建叠加，切歌/查看最近播放列表时出现周期性长帧。
- **建议方向**：排序前一次性预计算排序键/统计值数组（如 `Map<songId, PlayStat>` 或按索引缓存），`compareSongsWith` 只做常量时间比较；歌单排序预计算名称拼音/创建时间键；统计排序可只对发生变化的歌曲做增量移动或仅在必要时重排，避免每次 `markRecent` 都整库排序 + 全量版本失效。**需实测确认**。

### 1.10 P-10 搜索逐首归一化与拼音缓存全清抖动

- **位置**：
  - `entry/src/main/ets/common/library/LibraryData.ets:9-16`（`matchesSongQuery` 每首 `searchText.trim()`）、`:18-35`（`filterSongs`）
  - `entry/src/main/ets/common/PinyinHelper.ets:23-28`（`putCache` 超限整表 `clear()`）、`:66-89`（`raw` 超限整表 `clear()`）、`:92-110`（`latin`）、`:126-151`（`initials`）、`:154-166`（`matches`）、`:168-183`（`normalize`）
- **触发/频率**：搜索输入 150ms 防抖后 `appliedSearchText` 变化触发全库 `filterSongs`；每次页面重建（空态/计数等）也可能再次触发；分组/排序/索引共用同一批拼音缓存。
- **证据**：
  - `filterSongs` 对每首歌调用 `matchesSongQuery`，其中每首再 `searchText.trim()`；`PinyinHelper.matches` 对 title/artist/album 三字段分别 `text.toLowerCase().indexOf(q)`、`latin(text)`、`initials(text)`，而 `raw/latin/initials` 各自维护缓存，超出 4000 条直接 `cache.clear()` 清空全部。
  - 大曲库搜索/分组/排序会让不同字段文本互相挤出缓存，导致后续反复调用 `Transliterator.transform` 与全量重算。
- **根因/影响**：搜索词归一化每首重复；拼音缓存策略是“满则全清”而非逐出/分区限额，大库下缓存命中率抖动，输入搜索和滚动分组都受影响。
- **建议方向**：查询词在 `filterSongs` 外层归一化一次并传入纯函数；为每首歌缓存可搜索文本（原文小写/全拼/首字母，随曲库内容版本失效）；`PinyinHelper` 缓存改为逐出策略（如超限删除最早若干条或分 `raw/latin/initials` 独立限额），避免全清。注意缓存不得成为跨页面 `@Trace` 依赖的替代品，派生仍需按现有版本字段失效；如迁移到 TaskPool 需验证 `Transliterator` 可用性。

### 1.11 P-11 O(n²) 删除与过滤

- **位置**：
  - `entry/src/main/ets/common/SongRemovalMath.ets:8-19`（`splitSongsByIds` 每首 `ids.indexOf(song.id)`）
  - `entry/src/main/ets/viewmodel/controllers/PlaylistController.ets:501-504`（`removeSongsFromPlaylist` 两次 `filter + indexOf`）、`:531-537`（`removeIdsFromPlaylists` 双层 `ids.indexOf`）
  - `entry/src/main/ets/viewmodel/controllers/BlocklistController.ets:360-369`（`handleCurrentBlocked` 每次 `indexOf` + `filter`）
- **触发/频率**：管理态全选删除、文件夹同步批量移除、云端清理、歌单批量移出、屏蔽当前歌曲。
- **证据**：`splitSongsByIds` 直接对每首歌调用 `ids.indexOf`；`removeIdsFromPlaylists` 在每个歌单的成员过滤与 removed 循环里重复 `ids.indexOf`；`handleCurrentBlocked` 对队列 `indexOf` 后 `filter`。
- **根因/影响**：N、K 上千时为 O(N×K) 字符串比较，属于用户可直接触发的批量操作路径。
- **建议方向**：在纯函数内先构造 `Set<string>`（`splitSongsByIds`、`isRemovingCurrent` 由调用方传入 `Set` 或内部建集合并保持旧签名兼容），队列/歌单过滤统一使用 `Set.has`。保持现有导出签名以兼容 `SongRemovalMath.test.ets`，或同步更新调用方与测试。

### 1.12 P-12 歌词页 `ForEach` 全量创建 + 每行依赖 `currentLyricIndex`

- **位置**：
  - `entry/src/main/ets/pages/LyricsPage.ets:551-563`（`lineSize/lineColor` 读 `currentLyricIndex`）、`:583-623`（`List + ForEach`、每行 `.animation(...)`、key 含 `${this.songId}_${index}_...`）
  - `entry/src/main/ets/pages/index/components/PlayerStageView.ets:124,177`（`currentLyricIndex: this.vm.currentLyricIndex`）
- **触发/频率**：进入歌词页一次性创建全部歌词 `Text`；每次高亮行切换（每句歌词/seek）所有行都读取 `currentLyricIndex` 并参与样式求值。
- **证据**：`LyricsPage` 使用 `ForEach(this.lyricLines, ...)` 而非 `LazyForEach`；行字体/颜色/字重三处直接比较 `this.currentLyricIndex`，且每行无条件挂 `.animation({ duration: LYRIC_HIGHLIGHT_MS })`；`PlayerStageView` 读取 `vm.currentLyricIndex` 并传入 `LyricsPage`，换行时也会带动父层参数重算。
- **根因/影响**：长歌词一次性创建全部节点；高频行号变化使所有行都成为依赖方，换行时产生整列表样式更新；父层跟随重建。
- **建议方向**：歌词列表改 `LazyForEach` + `ArrayDataSource<LyricsLine>`（保持 `LyricsLine` 普通类）；抽叶子行组件，仅当前/旧行响应高亮变化（或把当前行判断留在叶子内部并把 `currentLyricIndex` 传入，而不是每行读取全局状态）；`.animation` 仅挂在会变化的行/属性上；`LyricsPage` 内部直接读取 `currentLyricIndex`（或叶子内部求值），避免 `PlayerStageView`/`PlayerPage` 因换行重建。需真机滚动/歌词跟随验收。

### 1.13 P-13 `LazyForEach` key 不稳定（含 index/coverVersion/layoutEpoch）

- **位置**：
  - `entry/src/main/ets/pages/index/components/CategoryDetailView.ets:296`（key 含 `index`、`layoutEpoch`）
  - `entry/src/main/ets/pages/index/sheets/GroupSongsSheet.ets:64`、`LyricsApplySheet.ets:125`（key 含 `coverVersion`）
  - `entry/src/main/ets/components/library/PlaylistSongEditor.ets:72-75,109-146,246`（`@Monitor` 直接整表重建，行内读 `vm.coverVersion`，`rowSource.setItems(rows)` 非 `setItemsIfChanged`）
  - `entry/src/main/ets/pages/index/components/SongListView.ets:222,229`（key 含 `layoutEpoch`）、`PlaylistsView.ets:158`（key 含 `layoutEpoch`）
  - `entry/src/main/ets/pages/index/components/LibraryPageView.ets:197-201`（`Tabs` 的 `ForEach` key 含 `listRowsLayout`）
- **触发/频率**：二级页排序/搜索/插入导致下标变化；任意封面补全递增 `coverVersion`；切换行/卡片布局递增 `layoutEpoch` 或改变 `listRowsLayout`。
- **证据**：上述 key 把“内容刷新信号”或全局下标放进身份标识；`ForEach`/`LazyForEach` 在 key 变化时销毁重建节点。`LibraryPageView` 的 Tabs key 含布局位，切换列表/网格会重建整组 TabContent。`PlaylistSongEditor` 在 `@Monitor('vm.libraryVersion','vm.blockedIds','vm.sortMode','vm.sortAscending', ...)` 中无条件 `rebuildRows()` 并 `setItems`。
- **根因/影响**：key 变化导致整批行销毁重建与封面重新加载、滚动/输入状态丢失；封面版本与布局切换本可通过参数更新/局部刷新解决。
- **建议方向**：身份 key 只使用稳定身份（如 `mode + song.id`，确有重复 id 时附加同 id 出现序号，而不是全局 index）；弹层行可用 `song.id + languageVersion`；封面更新通过 `CoverArt.path` 变化或受影响行 `onDataChange` 局部刷新；布局切换保留 Tabs 节点并更新列表参数；`PlaylistSongEditor` 仅在查询/过滤/排序真正变化时重建，并复用行对象（`setItemsIfChanged`）。**需人工验收**滚动位置、选择状态与界面不闪。

### 1.14 P-14 行组件依赖全局 `@Trace` 与线性查找

- **位置**：
  - `entry/src/main/ets/pages/index/components/SongListView.ets:74-111`（每行读 `coverVersionForUi()`、`vm.isPlaying`、`isFavoriteForUi(song.id)`、`cloudSyncBadgeState`、`isCloudSongDownloading(song.id)`）
  - `entry/src/main/ets/pages/index/components/CategoryDetailView.ets:141-161`（同上，另加 `nasImporter.downloadProgressForSong/isSongQueued/isSongImporting/isSongCompleted` 等每行多次查询）
  - `entry/src/main/ets/pages/index/components/SongEntryView.ets:47-59,88-90,127-129`（`isDownloading()` 每次读 `appUiState.cloudAudioDownloadingIds.indexOf(this.songId)`，`effectiveCloudState()` 与 `downloading:` 各调用一次）
  - `entry/src/main/ets/viewmodel/PlayerViewModel.ets:2300-2310`（`isFavoriteForUi` 读 `playlistVersion` 后每次 `playlist.songIds.indexOf(songId)`）
- **触发/频率**：播放/暂停切换、任意封面补全（`coverVersion` 批量递增）、云同步角标变化、下载开始/结束、收藏/歌单增删；每次所有可见行重新求值。
- **证据**：行构建直接读取全局 `vm.isPlaying`、`vm.coverVersion`、`vm.cloudBadge`、`playlistVersion` 与全局数组 `indexOf`；`isFavoriteForUi` 每次线性查找收藏歌单 `songIds`；`CategoryDetailView` 每行多次调用 NAS 下载相关查询（内部同样可能为数组扫描）。
- **根因/影响**：行级状态没有按行/按项失效，任何全局版本变化都会让所有可见行重新计算；收藏/下载集合用数组线性查找，收藏多或行多时为 O(行数×集合大小)。
- **建议方向**：收藏集合用 `@Trace favoriteIds: Set<string>` 或增量索引（只在收藏变更时失效）；下载集合提供 `Set`/`has(id)` O(1) 查询，减少每行重复调用；`playing` 仅当前歌曲行读取 `vm.isPlaying`（如 `isCurrent && vm.isPlaying` 短路，或无当前项时避免全行依赖）；封面更新只通知 `coverPath` 变化的行，避免行构建读取全局 `coverVersion`（遵守“歌曲列表派生不得依赖 coverVersion”规则）。**需真机验证**滚动/刷新时的重渲染范围。

### 1.15 P-15 CoverArt 版本监听重复排程、分组/歌单行未延迟加载

- **位置**：
  - `entry/src/main/ets/components/CoverArt.ets:47-57`（`aboutToAppear` 先 `applyCachedCover` 判断缓存，命中则直接返回）、`:90-107`（`scheduleLoad/cancelScheduledLoad`）、`:132-138`（`@Monitor('version')` 无条件 `scheduleLoad()`）
  - `entry/src/main/ets/components/SongRow.ets:160`、`SongCard.ets:213`（传入 `deferLoad: true`）
  - `entry/src/main/ets/components/CollectionRow.ets`、`CollectionCard.ets`（未传 `deferLoad`；当前 `deferLoad` 仅 4 处出现，组件内仅读取）
- **触发/频率**：封面版本递增（云端封面分批恢复多次、批量补封面）；分组/歌单 Tab 切换与快速滚动新建行。
- **证据**：`CoverArt` 的 `aboutToAppear` 已对“缓存精确命中”短路，但 `@Monitor('version')` 直接调用 `scheduleLoad()`：即使当前 `path` 未变且已满足缓存，`deferLoad: true` 的行也会取消旧定时器并重新挂 90ms 定时器；`CollectionRow/CollectionCard` 未传 `deferLoad`，新建行立即进入解码队列。
- **根因/影响**：全局 `coverVersion` 变化让每个可见 CoverArt 重建定时器/重新请求；分组/歌单行未享受延迟加载，快速滚动时与歌曲行争抢解码队列。
- **建议方向**：`version` 监听先判断同路径是否已满足缓存（复用 `isSatisfiedFromCache()` 等）再决定是否加载；`CollectionRow/CollectionCard` 的 `CoverArt` 补 `deferLoad: true`；长期来看行级封面更新改由单项 `path` 变化或定向通知驱动，减少对全局版本号的依赖。**需真机验收**切歌/滚动封面显示与闪烁。

### 1.16 P-16 共享封面 morph 每帧触发整页重算与每帧改布局尺寸

- **位置**：
  - `entry/src/main/ets/pages/Index.ets:60-62`（`@Local coverMorph/morphActive`）、`:889-898`（`onContentDidScroll` 每帧写入）、`:617-692`（`RootContent` 读取 `coverMorph` 计算 morph 尺寸）、`:912-939,994-1019`（`RootOverlayView`/`PlayerDock`/`bindSheet` 参数）
  - `entry/src/main/ets/pages/index/components/RootOverlayView.ets:31-57`
- **触发/频率**：播放页/歌词页 `Swiper` 跟手滑动期间每个 `onContentDidScroll` 事件（约 60fps）。
- **证据**：`onContentDidScroll` 每次事件直接写 `this.coverMorph = morphProgress; this.morphActive = ...`（896-897）；`RootContent`/`build` 读取这些 `@Local` 并重算 `morphX/morphY/morphSize/morphRadius/morphContentScale` 与子组件参数；`RootOverlayView` 的共享封面每帧改 `width/height/borderRadius`，会触发布局重新 measure。
- **根因/影响**：高频动画状态放在页面级 `@Local`，导致整个页面构建与子组件参数求值随每帧执行；直接改几何尺寸比 transform 更昂贵。**需实测确认**帧耗时。
- **建议方向**：抽独立 `@ObservedV2` 的 MorphState（`@Trace` 字段），仅共享封面覆盖层与需要它的叶节点读取；写入前按 epsilon 去重；封面尺寸固定布局，优先用 `scale/translate` 驱动过渡，减少每帧 `width/height/borderRadius` 变化。符合 V2 规则，不存 AppStorage。**需真机验收**跟手动画与布局不跳动。

### 1.17 P-17 其他中低优先级（归并清单）

| 项 | 位置 | 问题与建议 |
|---|---|---|
| P-17a | `pages/index/sheets/QueueSheet.ets:47,51-54,61,136,145,199` | `queueCount()` 在 `build` 的头部/空态/动作区多次调用，每次 `currentQueueSongs().length` 触发全队列/全库可见歌曲派生；一次渲染只求值一次并作为参数下发。 |
| P-17b | `pages/index/IndexAssembly.ets:388-394` | `currentUiKey()` 每次 `selectedIds.join(',')` 拼接；选择态变化频繁时产生额外字符串分配，建议由选择版本号/计数驱动。 |
| P-17c | `pages/index/IndexAssembly.ets:422-439` | `detailHasHiddenCloudSongs` 对每首歌 `playlist.songIds.indexOf`，O(songs×songIds)；先建 `Set` 或按歌单成员缓存/计数。 |
| P-17d | `pages/settings/SettingsSheets.ets:47,102-107,132,155,167,253,459`、`SettingsSections.ets:256-257,300-306` | 屏蔽名单 `blockedSongs()` 在一次 build 多次调用（107/132/155/167），每次遍历 `blockedIds` 建数组；文件夹行逐个 `folderSongCount(uri)` 全库扫描（`MusicFolderRegistry.folderSongCount`），列表用非懒加载 `ForEach`。建议一次渲染只派生一次、构建 `Map<uri,count>`/直接统计、长列表改 `LazyForEach`。 |
| P-17e | `pages/index/sheets/webdav/NasUploadSheet.ets:347,361` | `controller.directories()` 在长度判断与 `ForEach` 各调用一次，控制器每次过滤+排序；派生一次或存入本地状态。 |
| P-17f | `pages/index/sheets/CloudAudioSheet.ets:193,275-286,319,442-443,458-459` | 选中态 `selectedIds.indexOf` 线性查找；`downloadableIds()/removableIds()` 在按钮 enabled/opacity 各重复求值；用 `Set` 表示选中并一次求值。 |
| P-17g | `pages/index/sheets/webdav/WebDavConnectionListView.ets:180-190` | 所有连接放在单个 `ListItem` 的 `Column` 内用 `ForEach`，无法使用列表回收；连接多时改 `ListItem` 级 `ForEach/LazyForEach`。 |
| P-17h | `pages/index/IndexBrowseController.ets:506-516` | `playFromList` 用 `vm.songs.indexOf(song)` 在数千首中线性查找；改走现成 `songFlatIndex`/id 索引或按 id 播放。 |
| P-17i | `viewmodel/controllers/CoverController.ets:104-107,307-315,346,372,425` | `pendingCoverSongs/coverFetching/embeddedChecked` 数组 `indexOf`、`releaseCoverPath` 每次遍历全部歌曲检查引用；改用 `Set`/引用计数 Map。 |
| P-17j | `components/Background.ets:199,213-287`、`components/library/LibraryTabs.ets:415-439`、`components/GridSurface.ets:177`、`components/ListSurface.ets:80`、`pages/LyricsPage.ets:621` | 全屏模糊（`VisualLevel.backgroundBlur()`）+ 多层全屏 `linearGradient`；Tabs 两侧渐隐使用 `DST_OUT + BlendApplyType.OFFSCREEN + renderGroup(true)`；Grid/List/Lyrics 启用 `fadingEdge(true)`。视为“需真机测量后再决定”的低优先级候选，可评估单层遮罩/普通渐变/按设备能力降级。 |

---

## 2. 冗余代码与重复实现

### R-1 FNV-1a 哈希重复

- **位置**：`entry/src/main/ets/service/cache/CloudAudioStore.ets:192-199`（`hash`）；`entry/src/main/ets/service/cache/CoverFileStore.ets:379-396`（`hashBytes`/`hash`，同一组 `0x811c9dc5`/`0x01000193` 与 `${toString(16)}_${length.toString(16)}` 输出）；`entry/src/main/ets/service/FormCardService.ets:66,576`（另一套 `HASH_MULTIPLIER=31` 的字符串散列生成封面/背景 key）。
- **重复内容/影响**：文件缓存名/封面 key 规则分散在两处逐字相同实现和一处相似实现；改算法易漏改导致旧缓存失配。
- **建议合并去向**：新增 `common/HashUtil.ets` 导出 `fnv1aString(text: string): string`、`fnv1aBytes(bytes: Uint8Array): string`（保持输出格式不变）；`FormCardService` 的 key 算法保留原名集中导出/标注兼容。相关单测：`CoverReference.test.ets`、`CoverDecodeQueue.test.ets`、`LibraryModel.test.ets` 回归。

### R-2 WebDAV 错误分类与文案双份

- **位置**：
  - 网络码→分类：`service/webdav/WebDavErrorMapping.ets:4-30`；分类→文案 key：`:32-65`
  - `pages/index/sheets/webdav/WebDavUi.ets:4-36`（与 `webDavErrorToastKey` 同序同 kind 的 if 链，返回 `$r(...)`）
  - HTTP 状态→分类：`service/webdav/WebDavClient.ets:20-31`（`errorKindForStatus`）与 `service/webdav/HttpDownloader.ets:20-31`（`mapHttpStatus`）逐条相同（401/403、404、405/501、默认 PROTOCOL）
- **重复内容/影响**：新增错误类型/状态码必须三处同步，已存在漂移风险；注释自述“需与 WebDavUi 保持一致”。
- **建议合并去向**：在 `WebDavErrorMapping.ets` 增补 `webDavErrorKindForHttpStatus(status: number): WebDavErrorKind`，`WebDavClient/HttpDownloader` 统一调用；错误分类→文案保留单一映射来源（`$r` 需字面量时可在 UI 保留按 kind 的 switch，但避免复制分类逻辑；或由单测校验 `webDavErrorToastKey` 与 UI 分支一致）。相关测试：`WebDavErrorMapping.test.ets`、`WebDavXml.test.ets`、`WebDavImportRules.test.ets`。

### R-3 WebDAV 连接查找与路径/端口规则重复

- **位置**：
  - 连接查找：`service/webdav/WebDavStreamRules.ets:5-13`（`findSavedWebDavConnection`）与 `service/webdav/WebDavImportRules.ets:31-39`（`findWebDavConnection`，前者所在文件已 import 后者）
  - 路径规范化：`model/WebDavConnection.ets:89-104`（`normalizedRootPath`）与 `common/WebDavPath.ets:10-28`（`normalizeRemotePath`）
  - 端口/主机校验与预览 URL：`model/WebDavConnection.ets:115-121,133-144` 与 `pages/index/sheets/webdav/WebDavConnectionFormView.ets:69-73,89-98,112-123,125-140`
- **重复内容/影响**：连接查找/路径/端口规则有多份变体，可能出现表单预览与实际保存/连接解析不一致。
- **建议合并去向**：`WebDavStreamRules.findSavedWebDavConnection` 委托 `findWebDavConnection(connectionId, connections, new Map<string, WebDavConnection>())`；把 `normalizeRemotePath` 移入无循环依赖的 common 模块供 `WebDavConnection.normalizedRootPath` 复用；在 `WebDavConnection.ets` 提供 `resolveWebDavPort(rawPort: number, useTls: boolean): number`、`isValidWebDavPort`、`isValidWebDavHost` 纯函数，表单复用；预览 URL 复用公共拼接函数。相关测试：`WebDavConnectionSync.test.ets`、`WebDavImportRules.test.ets`、`WebDavStreamRules.test.ets`、`WebDavPath.test.ets`。

### R-4 Fisher-Yates 洗牌三份

- **位置**：`viewmodel/PlaybackQueue.ets:187-197`、`viewmodel/OnlinePlaybackQueue.ets:50-62`、`viewmodel/LibraryShuffle.ets:33-47`（三处 `for (let i = order.length - 1; i > 0; i--)` + `Math.floor(Math.random() * (i + 1))`）。
- **重复内容/影响**：随机算法与遍历方向三份维护；修改或修复边界需要同步三处。
- **建议合并去向**：在 `common/ArrayUtils.ets` 提供 `shuffledCopy<T>(items: T[], random: () => number): T[]`（显式泛型与随机源注入，便于单测固定序列），或由 `LibraryShuffle` 导出通用洗牌 helper 供两队列复用；保持各自缓存失效逻辑不变。相关测试：`PlaybackQueue.test.ets`、`OnlinePlayback.test.ets`、`LibraryShuffle.test.ets`。

### R-5 曲库规则常量/谓词/筛选分散

- **位置**：
  - `isGroupListMode`：`pages/index/IndexViewQueries.ets:11-14`、`IndexListPresenter.ets:80-83`、`IndexDetailPresenter.ets:194-197`、`common/library/LibraryData.ets:246-249`
  - `isSearching`：`pages/index/IndexSearchSortController.ets:77-79`、`IndexListPresenter.ets:85-87`、`IndexDetailPresenter.ets:203-205`
  - 排序合法性：`pages/index/LibrarySortStorage.ets:56-75` 硬编码合法字段，与 `common/library/LibraryTypes.ets:33-49,75-78` 的 `SONG_SORT_OPTIONS/ALBUM_SORT_OPTIONS/NAS_SORT_OPTIONS/PLAYLIST_SORT_OPTIONS` 重复；`IndexDetailPresenter.ets:134` 用 `=== 1` 表示 `PlaylistSortMode.CREATED_AT` 魔数
  - 来源筛选：`pages/index/IndexSearchSortController.ets:134-143` 与 `IndexListPresenter.ets:52-59` 重复，已有 `pages/index/LibrarySourceFilter.ets:22-30`（`songMatchesSource`）
- **重复内容/影响**：新增视图/排序字段需改多处，校验与面板选项可能不一致；根页/详情页筛选口径可能漂移。
- **建议合并去向**：把 `isGroupListMode`/`isSearching` 收口到 `common/library/LibraryTypes.ets` 或 `LibraryData.ets`；`normalizeDetailSortMode` 由对应 option spec 的 mode 集合生成合法集合；用 `PlaylistSortMode.CREATED_AT` 替换魔数；`LibrarySourceFilter.ets` 增加 `applySourceFilter(songs, filter, cloudAvailable)` 供两处共用（根分类是否应用由调用方参数控制）。相关测试：`IndexViewQueries.test.ets`、`IndexListPresenter.test.ets`、`DetailPresenterMode.test.ets`、`LibraryModel.test.ets`、`LibraryTabs.test.ets`。

### R-6 音频扩展名/MIME 映射四处维护

- **位置**：
  - `common/WebDavPath.ets:196-221`（`guessAudioExtension`：MIME→扩展名，默认 mp3）
  - `service/ShareService.ets:145-174`（`extensionFromMime`：MIME→带点扩展名）
  - `service/webdav/WebDavUploadRules.ets:129-150`（`webDavUploadContentType`：扩展名→MIME）
  - `service/LoudnessTagService.ets:79-83`（手写 `.flac/.ogg/.opus/.wav/.aac` 无标签快速返回）
- **重复内容/影响**：同一组 mp3/flac/wav/m4a/aac/ogg/opus 在四处用不同方向的分支维护；新增格式或修正 MIME 容易漏改。
- **建议合并去向**：抽 `common/AudioFormats.ets` 统一 `extensionForMime(mime: string): string`、`mimeForExtension(fileName: string): string`、`isTagWritableExtension(ext: string): boolean`（或扩充 `FolderPath` 的扩展名清单）；`WebDavPath/ShareService/WebDavUploadRules/LoudnessTagService` 复用。相关测试：`WebDavImportRules.test.ets`、`WebDavUploadRules.test.ets`、`WebDavPath.test.ets`、`WebDavXml.test.ets`。

### R-7 文件名/路径/URI 解码工具重复

- **位置**：
  - `common/LrcImport.ets:7-15`（`lrcFileName`）与 `common/FolderPath.ets:88-108`（`fileNameOf`）同逻辑
  - `service/webdav/WebDavUploadRules.ets:67-76`（`uploadBaseName`）重复取文件名与 `decodeURIComponent`；与 `sanitizeNamePart`（`:43-52`）对应 `ShareService.ets:176-184`（`safeFileName`）
  - `decodeURIComponent` try/catch 重复：`common/FolderPath.ets:48,104`、`common/LrcImport.ets:11`、`service/MusicFolderService.ets:390`、`common/WebDavPath.ets:189`、`viewmodel/SongInfoPresenter.ets:57`、`service/webdav/WebDavUploadRules.ets:72`
- **重复内容/影响**：路径边界（query/fragment、反斜杠、非法编码、非法字符）修复需改多处，清洗规则常量重复。
- **建议合并去向**：`LrcImport.lrcFileName` 直接委托 `FolderPath.fileNameOf`；`FolderPath` 增加/导出安全解码与目录归一 helper，`WebDavUploadRules.uploadBaseName` 复用；把文件名清洗合并到 `common/FolderPath.ets` 或新 `common/FileName.ets` 的 `sanitizeFileName(name, maxLen, fallback)`，`ShareService/SongSaveService/WebDavUploadRules` 共用（注意保持各自差异：ShareService 长度与 fallback 不同）。相关测试：`FolderPath.test.ets`、`LrcImport.test.ets`、`WebDavUploadRules.test.ets`、`WebDavPath.test.ets`。

### R-8 已有工具/封装未复用

- **UUID**：`common/IdUtil.ets:4-16` 已提供 `generateUuid/isUuidFormat`，但 `service/AccountService.ets:81,162`、`service/webdav/WebDavConnectionStore.ets:172`、`service/webdav/WebDavDownloadService.ets:62` 直接 `util.generateRandomUUID()`；`PlaylistController.ets:439`、`SongIdDebugService.ets:17` 调 `CacheService.isUuid`（薄包装）。建议统一走 `IdUtil`，`AccountService` 可用 `generateUuid()`；保持 `CacheService` 薄包装向后兼容。
- **debounce**：`common/Debouncer.ets:10-23` 已提供 `schedule/cancel`，但 `components/library/LibraryHeader.ets:47-56`、`pages/index/sheets/SheetHostView.ets:81-90`、`pages/index/IndexBrowseController.ets:202-207` 手写 `clearTimeout + setTimeout`；`components/CoverArt.ets:43,90-107` 手写单个 `loadTimer`。建议复用 `Debouncer`（CoverArt 需保留 `deferLoad` 分支逻辑）。
- **RDB 事务/ResultSet**：`service/RdbUtils.ets:5-50` 已有 `closeResultSet/safeRollback/runInTransaction`（`runInTransaction` 目前私有且仅 `updateRowsById` 使用），但各 Store 大量手写 `beginTransaction/commit/rollBack` 与 `try { resultSet.close() } catch`：代表位置 `service/NightSeaDatabase.ets:449,645,735,842`、`service/cache/PlaylistRepository.ets:148,222`、`service/cache/SongRepository.ets:153`、`service/cache/BlockedRepository.ets:106,176`、`service/cache/PlayStatsRepository.ets:116`、`service/CacheService.ets:228`、`service/webdav/WebDavConnectionStore.ets:150`、`service/cloud/CloudLyricStore.ets:63`、`CloudMemberCoverStore.ets:88,165`、`CloudSongFileStore.ets:87`、`CloudSongMetaStore.ets:179`、`CloudTableRegistry.ets:133`、`CloudTableApi.ets:239`、`CloudUploadStore.ets:71,107,137`、`CloudPlaylistDeleteQueue.ets:63`。建议导出通用 `runInTransaction` 并替换，统一 `closeResultSet`。
- **文件清理/目录创建**：`common/FileUtil.ets:17-44` 已有 `removeFile/removeFileQuiet/ensureDir`，但 `service/webdav/HttpDownloader.ets:11-18`（`deleteQuietly` 与 `removeFileQuiet` 同构）、`service/FormCardService.ets:586`（`cleanupBackdrops`）、`service/ShareService.ets` 与 `service/webdav/WebDavDownloadService.ets` 清理逻辑手写；建议复用并可按需抽 `clearDirectory(dir, keepPath?)`。
- **后台失败日志**：`common/SafeTask.ets:15-17` 规定统一格式 `code/message`，但部分位置仍手写 `Logger.warn(... ${err.code} ${err.message})`（如 `viewmodel/controllers/BlocklistController.ets:111,186`）。建议后台失败统一 `noteFailure(scope, action, err)`；保留静默分级 `// silent-ok` 规范。
- **toast 转发**：`viewmodel/hosts/PlaybackHosts.ets`、`LyricsHosts.ets`、`LibraryHosts.ets`、`CloudHosts.ets` 各自定义同构的 toast 转发函数（如 `PlaybackHosts.ets:96,114,139`、`LyricsHosts.ets:68`、`LibraryHosts.ets:171,231,245,343,365`、`CloudHosts.ets:146,188`）；可抽公共 `bindHostToast(ctx)` 或直接绑定，减少四份重复。

### R-9 重复 UI 模板

- **确认对话框**：`showAlertDialog(` 在当前源码共 16 处（`pages/SettingsPage.ets:221,248,270`、`pages/settings/SettingsSheets.ets:111,255,294`、`pages/index/components/CategoryDetailView.ets:114`、`pages/index/IndexManageController.ets:245,265`、`pages/index/SelectionActionController.ets:104,171,202`、`pages/index/sheets/CloudAudioSheet.ets:323`、`pages/index/sheets/QueueSheet.ets:99`、`pages/index/sheets/webdav/WebDavConnectionFormView.ets:255`、`pages/index/sheets/webdav/WebDavConnectionListView.ets:54`），均为 `title/message/autoCancel` + 取消/危险色确认按钮模板。建议抽 `common/Dialog.ets` 的 `showConfirmDialog(ui: UIContext, title: ResourceStr, message: ResourceStr, confirmLabel: ResourceStr, onConfirm: () => void)`，保留文案 key 与按钮顺序。
- **收藏心形弹跳动画**：`components/SongRow.ets:77-96`、`components/SongCard.ets:73-92`、`pages/PlayerPage.ets:303-322`、`pages/LyricsPage.ets:268-287`（双重 `animateTo` + token 失效 + 常量同构）。建议抽公共动画 helper/收藏按钮组件，避免行为漂移。
- **WebDAV/NAS 连接行**：`pages/index/sheets/webdav/WebDavConnectionListView.ets:74-129`（`ConnectionRow`）与 `NasUploadSheet.ets:89-127`（`ConnectionRow`）同构（`externaldrive-3` 图标、标题/副标题、圆角行高）。建议抽公共 `WebDavConnectionRow`（或通用 `NavRow`）。
- **Sheet 底部双按钮**：`pages/index/sheets/CreatePlaylistSheet.ets:45-75`、`NasUploadSheet.ets:239-271`、`WebDavConnectionFormView.ets:390-440`、`WebDavLoginPrompt.ets:73-122`，结构均为 `Row` + 两个等宽胶囊按钮（取消 `WHITE_05/TEXT_2`，确认 `ACCENT/ON_ACCENT`，加载态 disabled）。建议抽 `components/SheetButtonRow.ets`（`@Param primaryLabel`、`@Param busy`、`@Event onCancel/onConfirm`），保持 `SHEET_BUTTON_*` 常量与无障碍文案。
- **Sheet 文本输入框 + 自动聚焦**：`CreatePlaylistSheet.ets:23-43,80-84`、`NasUploadSheet.ets:201-230`、`WebDavLoginPrompt.ets:153,195`、`WebDavConnectionFormView.ets:199`（同一套高度/内边距/字色/背景/圆角/描边/光标/EnterType/`defaultFocus`/延迟 `requestFocus`）。建议抽 `components/SheetTextField.ets`（保持各输入框 id 与聚焦行为不变）。
- **空态**：`NasUploadSheet.ets:131-142,347-358` 手写 `Icon + Text` 居中列，可复用 `components/EmptyStateView.ets`（保留 `fill`/文案）；`components/library/SongPickerEmptyState.ets:15-26` 与 `:43-54` 两个分支渲染完全相同的 `EmptyStateView(no_matching_songs + clear_search)`（`query` 分支与默认兜底重复），可合并。
- **WebDAV Sheet 壳**：`pages/index/sheets/webdav/WebDavImportSheet.ets:24-65` 与 `pages/settings/SettingsSheets.ets:576-623`（`SettingsNasSheet`）的标题/`headerBottomGap`/返回处理高度相似；`components/SheetScaffold.ets:131-159` 的 `fillHeight` 两分支除 `.height('100%')` 外逐行相同。建议 WebDAV 面板抽 `webDavSheetTitle`/壳复用，`SheetScaffold` 合并为单 `Column`（条件设置高度）。
- **设置页分段/Toggle 行**：`pages/settings/SettingsSections.ets:328,435` 两处 `TabSegmentButtonV2` 分段行同构；`WebDavConnectionFormView.ets:284-330`（`HttpToggleRow`/`SelfSignedToggleRow`）与 `SettingsSheets.ets:420` 的 `Toggle` 行重复，已有 `pages/settings/SettingsRow.ets:96-112` 实现同款 Toggle。建议抽 `SettingsSegmentRow` 并复用/扩展现有 `SettingsRow`。

### R-10 已有纯函数/同步入口未复用

- **位置**：
  - `common/library/LibraryData.ets:251-260` 已实现 `flattenSongGroups`，生产代码零调用（仅测试引用），`pages/index/IndexListPresenter.ets:90-102`（`gridSongs`）与 `:144-151`（`playAllSongsForView`）手写相同按组铺平循环。
  - `pages/index/IndexAssembly.ets:136-137` 注释声明 `dataSourceSync` 是 `setItems / notifyRange` 唯一入口，但 `pages/index/IndexTabsController.ets:320-324`、`IndexSearchSortController.ets:270`、`IndexBrowseController.ets:218-223` 直接调用数据源 `setItemsIfChanged/setItems/notifyRange`。
  - `service/cache/CoverCacheStore.ets:297-307` 的私有 `coverCacheKey/coverKeySize`（`${path}@${size}` 编解码）可移入 `common/CoverSizes.ets`（已有 `quantizeCoverDecodeSize` 且被 `CoverArt` 复用）以便单测与统一维护。
- **重复内容/影响**：绕过统一数据源同步入口容易遗漏失效/可见项刷新；铺平/缓存 key 规则无法在纯函数层单测复用。
- **建议合并去向**：`IndexListPresenter` 改调 `flattenSongGroups`（`gridSongs` 仍需同时重建 id→下标索引，可抽带回调的重载或循环后复用铺平结果）；`IndexDataSourceSync` 增补 `syncPlaylists/notifyPlaylistRange/syncNasDetail` 等入口供三处调用；封面缓存 key 编解码移入 `CoverSizes.ets` 并保持 `path@size` 格式。相关测试：`LibraryModel.test.ets`、`CoverSizes.test.ets`、`CoverDecodeQueue.test.ets`、`IndexListPresenter.test.ets`。

### R-11 安全 JSON.parse 模板重复

- **位置**（示例）：`service/cache/LyricsCacheStore.ets:201,250,271,401,444`、`service/cache/PlaylistRepository.ets:44,265`、`service/cache/SongRepository.ets:71`、`service/cache/PlayStatsRepository.ets:79`、`service/cache/BlockedRepository.ets:207,261`、`service/cache/CoverMetadataStore.ets:134,166`、`service/FormCardService.ets:316`。
- **重复内容/影响**：均为 `try { JSON.parse(raw) ... } catch { 回退默认值 }`，回退策略分散，重复模板多。
- **建议合并去向**：低优先级。若要统一，在 `common/JsonParse.ets` 提供按明确返回类型的辅助函数（如 `parseStringArray(raw: string): string[]`），避免 `any/unknown/as` 绕过校验，并逐处对齐现有回退值；在未编写对应单测前不建议一次性替换。

---

## 3. 可复用函数、方法与模块

| ID | 复用对象（现有/建议新增） | 重复/来源位置 | 说明（API、约束与测试影响） |
|---|---|---|---|
| U-1 | 新增 `common/HashUtil.ets` | `CloudAudioStore.ets:192-199`、`CoverFileStore.ets:379-396`、`FormCardService.ets:566-579` | 建议导出 `fnv1aString(text: string): string`、`fnv1aBytes(bytes: Uint8Array): string`，输出格式保持 `hashHex_lengthHex`；FormCard 简单散列如需兼容旧 key 单独导出 `formCardHash`。补固定向量单测；回归 `CoverReference/CoverDecodeQueue/LibraryModel` 测试。 |
| U-2 | 新增 `common/ArrayUtils.ets`（或扩充 `LibraryShuffle` 导出） | `PlaybackQueue.ets:187-197`、`OnlinePlaybackQueue.ets:50-62`、`LibraryShuffle.ets:33-47`；`LibraryIndexLetters.ets:75-89`（`sameStringArray`）、`IndexViewQueries.ets:46-56`（`sameTabOrder`） | 建议 `shuffledCopy<T>(items: T[], random: () => number): T[]`（注入随机源）、`sameArrayItems<T>(a: T[], b: T[]): boolean`；原导出可保留薄委托减少调用方改动。回归 `PlaybackQueue/OnlinePlayback/LibraryShuffle/IndexViewQueries` 测试。 |
| U-3 | 扩充 `service/webdav/WebDavErrorMapping.ets` + 复用 `findWebDavConnection` | `WebDavClient.ets:20-31`、`HttpDownloader.ets:20-31`、`WebDavStreamRules.ets:5-13`、`WebDavImportRules.ets:31-39`、`WebDavConnection.ets:89-104,115-121,133-144`、`WebDavConnectionFormView.ets:69-73,89-98,112-123,125-140` | 导出 `webDavErrorKindForHttpStatus(status: number): WebDavErrorKind`；`findSavedWebDavConnection` 委托 `findWebDavConnection(..., new Map())`；路径规范化移入无循环依赖模块；端口/主机校验纯函数放 `WebDavConnection.ets`。`$r` 需字面量，文案映射保持按 kind 的 switch，键列表与 `webDavErrorToastKey` 由单测保证一致。回归 WebDAV 相关 4 组测试。 |
| U-4 | 扩充 `common/FolderPath.ets`（或新 `FileName.ets`） | `LrcImport.ets:7-15`、`FolderPath.ets:88-118`、`WebDavUploadRules.ets:43-52,67-76`、`ShareService.ets:145-184`、`SongInfoPresenter.ets:57`、`WebDavPath.ets:189`、`MusicFolderService.ets:390` | 建议 `fileNameOf` 复用、`decodeUriComponentSafe`、`sanitizeFileName(name, maxLen, fallback)`；音频 MIME/格式映射可同模块或 `AudioFormats.ets` 统一（见 R-6）。注意 `FolderPath.fileExtensionRaw` 被 `FolderPath.test.ets` 引用，不宜直接删导出。 |
| U-5 | 现有工具直接复用 | `IdUtil.ets:4-16`、`Debouncer.ets:10-23`、`RdbUtils.ets:5-50`、`FileUtil.ets:17-44`、`SafeTask.ets:15-27`、`hosts/*Hosts.ets` | 统一 `generateUuid/isUuidFormat`；`Debouncer` 替换手写单定时器；导出 `runInTransaction` / 复用 `closeResultSet`；`removeFileQuiet/ensureDir` 替换手写清理；后台失败用 `noteFailure`；toast 转发 helper。改动面广但不改业务语义，优先按文件小步替换并跑 gate + 相关单测。 |
| U-6 | 新公共 UI 组件/工具 | 见 R-9 各位置 | `common/Dialog.ets` 的 `showConfirmDialog`；`components/SheetButtonRow.ets`（`@Param primaryLabel: ResourceStr`、`@Param busy: boolean`、`@Event onCancel/onConfirm`）；`components/SheetTextField.ets`；`components/NavRow.ets` 或 `WebDavConnectionRow`；复用 `EmptyStateView`；心形弹跳动画 helper。统一 `@ComponentV2/@Param/@Event`，保持现有 id、a11y、文案与动画常量；需人工 UI 回归。 |
| U-7 | 曲库规则纯函数收口 | 见 R-5、R-10 | `LibraryTypes.ets` 增 `isGroupListMode(mode: number)`/`isSearchingQuery(text: string)`；`LibrarySourceFilter.ets` 增 `applySourceFilter(songs: Song[], filter: number, cloudAvailable: boolean): Song[]`；`LibrarySortStorage` 从 option 列表派生合法排序集合；`IndexListPresenter` 复用 `flattenSongGroups`；`CoverSizes.ets` 承接缓存 key 编解码纯函数。回归 `IndexViewQueries/IndexListPresenter/DetailPresenterMode/LibraryModel/LibraryTabs/CoverSizes` 测试。 |
| U-8 | （可选，低优先级）`common/JsonParse.ets` | R-11 所列文件 | 仅在能保持严格类型且所有调用处回退值逐个对齐时再合并；先补单测覆盖非法 JSON、空串、类型不符字段；不引入 `any/unknown/as` 规避。 |

---

## 4. 未使用代码与可收窄导出

### D-1 零调用 public 方法（在当前 `entry/src` 主源码与测试中搜索仅匹配到定义处）

| 方法 | 位置 | 说明/建议 |
|---|---|---|
| `playlistsEmptyForUi()` | `pages/index/IndexDetailPresenter.ets:162` | 实际使用的是 `visiblePlaylistsEmptyForUi()`（`IndexAssembly.ets:986`）；可删除或改为委托。 |
| `applyCredential(openID, unionID)` | `service/AccountService.ets:132-143` | `login()` 内联了凭据合并/保存（待核对 100-118）；可让 `login()` 复用或删除。 |
| `getMeasuredSongId()` | `service/audio/AudioLoudnessController.ets:63` | 无调用；可删除。 |
| `getCurrentArtwork()` | `service/audio/AudioMetadataWriter.ets:63` | 无调用（投播改用 `getArtworkForSong`，待核对）；可删除。 |
| `getFavorite()` | `service/audio/PlaybackSessionBinder.ets:82` | 无调用；可删除。 |
| `requestLyricsRebuild()` | `viewmodel/PlayerViewModel.ets:2626` | 无调用（`LyricsUiSignalController.requestRebuild` 内部使用 `:85`）；可删除。 |
| `getCloudAudioUsage()` | `viewmodel/controllers/CloudAudioController.ets:446` | 无调用，且与 `CloudBadgeSnapshot`/`CloudLibraryRules.summarizeCloudFiles` 统计逻辑重复（待核对）；建议删除或委托统一统计。 |
| `bumpSourceVersion()` | `viewmodel/controllers/LyricsController.ets:454` | 无调用（其他路径直接 `host.bumpLyricsSourceVersion()`）；可删除。 |

> 这些方法在主源码和 `entry/src/test` 均无引用；删除属后续代码任务，删除前再全仓搜索确认无动态/反射调用。

### D-2 仅内部（或仅同文件+单测）使用、可收窄导出的符号（候选）

- `common/FolderPath.ets:111` `fileExtensionRaw`：同文件 `:122,145` 与 `entry/src/test/FolderPath.test.ets:9,59` 使用；若需保留单测则保留导出，否则改私有并调整测试。
- `common/MediaA11y.ets:5,24` `joinA11yParts`/`cloudStateA11yText`：仅同文件 `:44,50-54` 使用，可去 `export` 或改私有函数。
- `common/WebDavPath.ets:30` `ensureRemoteTrailingSlash`：仅同文件 `:123` 使用，可改私有。
- `common/TimerScheduler.ets:6` `SystemTimerScheduler`：仅同文件 `:16` 创建 `systemTimerScheduler` 使用，可改非导出类。
- `common/library/LibraryTypes.ets:41` `TRACK_NUMBER_SORT_OPTION`：仅同文件 `:43` 使用，可改私有常量。
- `viewmodel/controllers/CloudTransferRules.ets:4` `STORAGE_RECHECK_EVERY_ATTEMPTS`：仅同文件 `:18` 使用，可改私有。
- 子 Host 接口（`pages/index/components/LibraryPageView.ets:39,46,69,82`、`service/cloud/CloudTableApi.ets:27`、`viewmodel/controllers/ImportController.ets:58,66,73` 等）当前按领域分组导出；如无外部引用可收窄为组合接口内部类型或去 `export`（需编译验证，低优先级）。

---

## 5. 建议实施切片（后续工作，本次不实施）

| 切片 | 范围（对应 ID） | 预期收益 | 风险/验证 |
|---|---|---|---|
| Slice 1：工具去重与低风险复用 | R-1～R-7、U-1～U-4、U-5（部分） | 减少重复实现与缓存 key/错误映射漂移，降低后续修改成本 | 保持导出签名/输出格式兼容；全量单测（重点 Hash/Array/WebDAV/路径）与 gate；低风险，可独立提交。 |
| Slice 2：O(n²) 与批量写库 | P-5、P-11、R-5/U-7 中纯逻辑部分 | 批量收藏/屏蔽/删除从 O(K×N) 降为线性；减少逐首事务与云端入队 | 涉及歌单成员/屏蔽状态持久化与云同步，需纯规则单测 + 仓储回归；验证收藏数、歌单顺序、屏蔽后当前歌曲切歌与徽标不变。 |
| Slice 3：列表派生与滚动/渲染热点 | P-1～P-4、P-10、P-17a/P-17c/P-17e/P-17h 相关 | 滚动/切标签/搜索构建成本下降，主线程长帧减少 | 严格遵守 `ARCHITECTURE-RULES.md`（不新增字符串缓存键、不依赖 `positionMs`、歌曲页派生不依赖 `coverVersion`）；回归 `IndexListPresenter/IndexDetailPresenter/IndexViewQueries/Pinyin` 等单测 + gate，需真机滚动/搜索/定位验收。 |
| Slice 4：主线程 IO 与云同步写放大 | P-6～P-9、P-15、P-17i | 播放期/启动期同步 IO 与全库统计/封面写放大下降 | 涉及桌面卡片跨进程快照、歌词索引与云同步最终一致性，需真机与日志验证；分批提交，每批 gate + 单测回归；云封面重 IO 迁 TaskPool 需先验证 Kit 能力。 |
| Slice 5：歌词/列表渲染与 UI 复用 | P-12～P-14、P-16、P-17d/P-17f/P-17g/P-17j、R-9、U-6 | 歌词长列表、列表重渲染与重复 UI 模板收敛；减少节点重建 | 涉及视觉/动画/无障碍，需人工 UI 验收（歌词跟随、滚动位置、切换布局、弹窗按钮、输入聚焦、封面显示）；先做不改行为的组件抽取，再做渲染结构调整。 |

---

## 6. 审计方法与限制

- **方法**：对 `entry/src/main/ets` 进行静态代码审查与调用链追踪，结合已确认的热点路径（滚动回调、build 期 host getter、批量操作循环、播放/歌词定时器、云同步推送、RDB/Preferences 存储）分析复杂度与触发频率；对关键发现用 `read`/`grep` 核对了当前 HEAD 的文件与行号。
- **限制**：
  - 未做真机/模拟器 Profiler、帧率或 IO 耗时采集；收益与优先级基于静态复杂度/频率推断，上线前应实测确认。
  - 未穷尽 widget 与所有设置/弹层细节；P-17 与 D-2 属于低优先级/候选清单，实施前需再次核对引用与测试影响。
  - 行号会随代码演进漂移；后续实施时以源码为准。
- **建议测量方式**（后续实施验证）：
  - 列表滚动/定位/页面切换：DevEco Profiler Frame、`hidumper -s RenderService -a "fps <窗口>"` 或抓取长帧 trace。
  - 批量操作与启动：统计 `IndexListPresenter.buildGroups/filterSongs` 调用次数与耗时日志、RDB/Preferences 写入次数、`FormCardService.updateLyric` 耗时。
  - 云同步封面/元数据：在 `CloudCoverController.buildCoverRows`、`CloudLibraryController.pushSongMetaAsync` 前后打点统计扫描歌曲数与耗时；对比优化前后。
