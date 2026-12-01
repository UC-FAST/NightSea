# 失效映射（唯一事实清单）

> 本文件是 NightSea 当前失效机制的唯一事实清单。新增/修改任何“会被 UI 读取的派生数据”时，先在这里找到对应域，再走唯一入口。
>
> 最后更新：2026-11-30。行号会漂移，按“域 / 方法名”搜索，不要按行号删除。

## 铁律

1. 所有领域版本号只能通过 `PlayerViewModel.bumpRevision(RevisionDomain.X)` 自增。
2. 不允许在其它文件/方法里写 `xxxVersion++`、`xxxVersion += 1` 或 `xxxVersion = ...`。
3. `AppUiState.languageVersion` 只能通过 `appUiState.bumpLanguage()` 写入。
4. `LibraryViewState.playlistCoverVersion` 只能通过 `state.bumpPlaylistCover()` 写入。
5. `AppStorage` 禁止新增 `*Version` 键；`@StorageProp` 只允许 `pages/index/components/SongEntryView.ets` 的 `cloudAudioDownloadingIds` 例外。
6. 本文件与 `scripts/check-invalidation.mjs` 必须同步更新；脚本失败即视为回归。

## 域映射

| Domain | 版本字段 | 真值（谁在变） | 触发动作 | 主要消费方 |
|---|---|---|---|---|
| `LIBRARY` | `libraryVersion` | `songs` | 导入、删除、排序、云恢复、文件夹同步、清缓存 | Index 的歌曲/分组/详情数据源、QueueSheet、PlaylistSongEditor、歌词页 |
| `PLAYLIST` | `playlistVersion` | `playlists` + 成员 | 新建/改名/删除歌单、成员增删、收藏切换、云歌单合并 | IndexDetailPresenter、PlaylistPicker、PlaylistSongEditor、歌曲信息 |
| `BLOCKED` | `blockedVersion` | `blockedIds` | 屏蔽/取消屏蔽/全部取消、云屏蔽合并 | 歌曲列表、分组列表、队列、详情、设置页屏蔽清单 |
| `COVER` | `coverVersion` | `Song.coverPath` | 本地封面补齐、云端封面恢复、清缓存 | 行/卡片封面、根层背景、播放页、迷你播放器、歌曲信息 |
| `QUEUE` | `queueVersion` | `PlaybackQueue` | 点歌、入队、移除、清空、播放失败跳过、队列物化 | QueueSheet、MiniPlayer、PlayerDock |
| `STATS` | `statsVersion` | 播放统计 | 播放完成、云统计合并、最近播放排序 | 歌曲列表“最近播放”排序 |
| `LYRICS_CONTENT` | `lyricsContentVersion` | `lyricsLines` | 歌词加载/清除/重新解析 | 歌词页 LazyForEach |
| `LYRICS_SOURCE` | `lyricsSourceVersion` | 歌词来源 | 来源切换、来源清空、保存歌词 | 歌曲操作面板、歌曲信息 |
| `LOUDNESS` | `loudnessVersion` | 响度增益 | 响度学习完成 | 歌曲信息面板 |
| `FOLDER_URIS` | `folderUrisVersion` | `folderUris` | 选择/移除音乐文件夹、旧 folderUri 迁移 | 设置页文件夹弹层、文件夹摘要 |
| `FOLDER_SYNC` | `folderSyncVersion` | 文件夹同步进度 | 开始/进度/完成/失败/恢复 | 设置页文件夹弹层、loading、行内歌曲数 |
| `CLOUD_SYNC_STATUS` | `cloudSyncStatusVersion` | 云角标/上传下载集合 | 云端文件状态刷新、上传/下载开始结束、同步状态变化 | 列表云角标、QueueSheet、设置页云状态 |
| `LANGUAGE` | `languageVersion` | 系统语言 | 系统语言变化 | 所有列表的 key/文案、设置页、弹层 |
| `PLAYLIST_COVER` | `playlistCoverVersion` | 歌单卡片封面/摘要 | 封面批量恢复、切回歌单页 | 歌单卡片、歌单行 |

## 新增域的步骤

1. 在 `entry/src/main/ets/viewmodel/state/RevisionDomain.ets` 加枚举值。
2. 在 `PlayerViewModel.bumpRevision` 的 `switch` 加一个 `case`，只写字段自增。
3. 在本文件的“域映射”表加一行：字段、真值、触发动作、消费方。
4. 在 `scripts/check-invalidation.mjs` 的 `DOMAIN_VERSIONS` 加字段名。
5. 跑 `devecocli check arkts`、`devecocli build`、`node scripts/check-invalidation.mjs`。
6. 若消费方在 `@Monitor`/`@Param` 中读取该字段，补一条矩阵用例。

## 常见错误

- **只改真值、不 bump**：UI 当前页不刷新，重新进入页面才看到新值。
- **bump 了错的域**：列表重建但目标组件不刷新；按“消费方”反查本表。
- **在控制器里 get + 1 再 set**：绕过唯一入口，脚本会拦截；改成 host 的 bump 回调。
- **把版本号写进 AppStorage**：V1 观察体系，V2 组件读不到；且未来可能 crash。
- **用 `@Computed` 缓存派生**：当前项目初始化时序不满足，禁止新增；用 build 内即时派生 + 本表版本号。
