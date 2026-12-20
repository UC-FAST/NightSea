# NightSea Toast 提示文案清单

> 统计范围：仅包含通过 `showAppToast` / `showToast` / `toast` 包装器触发的 `PromptAction.showToast` 提示。
> 不包含通知栏、`AlertDialog`、`PromptAction.showDialog`、页面空状态和无障碍文案。
> 数据来源：`entry/src/main/resources/base/element/string.json`、`entry/src/main/resources/base/element/plural.json`。
> 共 **117 个唯一 Toast 文案 key**，按功能分为 11 组。
> 生成日期：2026-11-27。

## 1. Toast 时长约定

| 常量 | 时长 | 说明 |
|---|---|---|
| `TOAST_SHORT_MS` | 1500ms | 简短状态反馈 |
| `TOAST_NORMAL_MS` | 1800ms | 常规操作反馈 |
| `TOAST_DEFAULT_MS` | 2000ms | 默认提示 |
| `TOAST_LONG_MS` | 2500ms | 长文案或需要更多阅读时间 |
| `TOAST_ERROR_MS` | 3000ms | 错误、失败提示 |

统一入口为 `common/Toast.ets` 的 `showAppToast(ui, message, duration)`；没有 `UIContext` 时静默忽略。

## 2. 播放与队列（18）

| Key | 中文（base） | 触发场景 | 时长 | 代码位置 |
|---|---|---|---|---|
| `no_songs_imported` | 请先导入本地音乐 | 空曲库时点击播放/暂停 | 2.0s (DEFAULT) | `PlayerViewModel.ets › toggle()` |
| `online_playback_mobile_data_warning` | 在线播放，注意流量消耗 | NAS 在线播放开始且当前处于非 Wi-Fi 联网环境 | 2.0s (DEFAULT) | `OnlinePlaybackController.ets › startOnlineTarget()` → `warnMobileDataIfNeeded()` |
| `playback_failed_skip` | 播放失败，已自动跳过 | 播放失败、曲库多于 1 首且未连续失败到上限，自动跳下一首 | 2.0s (DEFAULT) | `PlayerViewModel.ets › handlePlayError()` |
| `open_audio_failed` | 无法打开音频文件 | 播放失败且无法跳过（音频文件打开失败） | 2.0s (DEFAULT) | `AudioService.ets › onError` → `PlayerViewModel.handlePlayError()` |
| `playback_failed` | 播放失败 | 播放失败且无法跳过（播放器播放失败） | 2.0s (DEFAULT) | `AudioService.ets › onError` → `PlayerViewModel.handlePlayError()` |
| `playback_error` | 播放出错，请重试 | 播放失败且无法跳过（播放异常） | 2.0s (DEFAULT) | `AudioService.ets › onError` → `PlayerViewModel.handlePlayError()` |
| `mode_sequence` | 顺序播放 | 切换播放模式为顺序播放 | 1.5s (SHORT) | `PlayerViewModel.ets › setPlayMode()` |
| `mode_single` | 单曲循环 | 切换播放模式为单曲循环 | 1.5s (SHORT) | `PlayerViewModel.ets › setPlayMode()` |
| `mode_shuffle` | 随机播放 | 切换播放模式为随机播放 | 1.5s (SHORT) | `PlayerViewModel.ets › setPlayMode()` |
| `mode_list` | 列表循环 | 切换播放模式为列表循环 | 1.5s (SHORT) | `PlayerViewModel.ets › setPlayMode()` |
| `set_play_next` | 已设为下一首播放 | 歌曲操作面板选择“下一首播放” | 1.5s (SHORT) | `SongActionController.ets › next()` |
| `added_to_queue` | 已加入播放队列 | 歌曲操作面板选择“加入播放队列” | 1.5s (SHORT) | `SongActionController.ets › addToQueue()` |
| `queue_song_already_present` | 已在播放队列中 | 将已在队列中的歌曲再次加入 | 1.5s (SHORT) | `SongActionController.ets › addToQueue()` |
| `cleared_queue` | 已清空播放列表 | 播放队列面板点击“清空播放列表” | 1.5s (SHORT) | `SheetHostView.ets › QueueSheet.onClear` |
| `missing_song_count` | 已移除 %d 首文件缺失的歌曲 | 启动/刷新时清理文件缺失的歌曲 | 2.5s (LONG) | `PlayerViewModel.ets › notifyMissingSongs()` |
| `continue_song_missing` | 未找到《%s》 | 应用接续时目标设备无法匹配歌曲 | 2.5s (LONG) | `PlayerViewModel.ets › applyContinuation()` / `flushContinueToast()` |
| `continue_nas_connection_missing` | 无法接续：本机未配置该 NAS 连接 | NAS 应用接续目标端找不到匹配的 NAS 连接 | 2.5s (LONG) | `NasContinuationRestorer.ets › startRestore()` |
| `continue_nas_unavailable` | 无法接续：NAS 无法访问或文件不存在 | NAS 应用接续目标端远端路径为空、连接预检不可用或不可达 | 2.5s (LONG) | `NasContinuationRestorer.ets › startRestore()` |

## 3. 曲库浏览、定位与来源筛选（5）

| Key | 中文（base） | 触发场景 | 时长 | 代码位置 |
|---|---|---|---|---|
| `current_song_not_in_list` | 当前播放的歌曲不在当前列表中 | 点击“定位当前播放”但歌曲不在当前列表/分组 | 1.5s (SHORT) | `Index.ets › locateCurrentSong()` |
| `current_song_not_in_any_playlist` | 当前播放的歌曲不在任何歌单中 | 歌单页点击“定位当前播放”但歌曲不在任何歌单 | 1.5s (SHORT) | `Index.ets › locateInPlaylists()` |
| `source_toast_all` | 全部歌曲 | 来源筛选切到“全部” | 1.5s (SHORT) | `Index.ets › cycleSourceFilter()`；key 由 `LibraryTypes.sourceFilterToastKey()` 映射 |
| `source_toast_local` | 已下载 | 来源筛选切到“本地” | 1.5s (SHORT) | `Index.ets › cycleSourceFilter()`；key 由 `LibraryTypes.sourceFilterToastKey()` 映射 |
| `source_toast_cloud` | 仅云端 | 来源筛选切到“云端” | 1.5s (SHORT) | `Index.ets › cycleSourceFilter()`；key 由 `LibraryTypes.sourceFilterToastKey()` 映射 |

## 4. 多选、收藏与屏蔽（7）

| Key | 中文（base） | 触发场景 | 时长 | 代码位置 |
|---|---|---|---|---|
| `favorites_cannot_delete` | 「我的收藏」不能删除 | 歌单页删除“我的收藏”；或选择删除时包含“我的收藏” | 1.5s (SHORT) | `Index.ets › onFavoritesBlocked 回调`；`SelectionActionController.confirmDeletePlaylists()` |
| `blocked_song` | 已屏蔽 | 单曲屏蔽成功 | 1.8s (NORMAL) | `Index.ets › confirmBlockSong()` |
| `already_blocked` | 已在屏蔽名单中 | 单曲已在屏蔽名单；外部导入命中已屏蔽歌曲 | 1.8s / 2.0s | `Index.confirmBlockSong()`；`ImportController.notifyImport()` |
| `favorited_count` | 已收藏 %d 首 | 多选收藏，实际新增若干 | 2.0s (DEFAULT) | `SelectionActionController.ets › like()` |
| `all_favorited` | 已在收藏中 | 多选收藏但所选均已在收藏 | 2.0s (DEFAULT) | `SelectionActionController.ets › like()` |
| `blocked_count` | 已屏蔽 %d 首，可在设置中恢复 | 多选屏蔽，实际新增若干 | 2.0s (DEFAULT) | `SelectionActionController.ets › blockSelected()` |
| `all_blocked` | 已在屏蔽名单中 | 多选屏蔽但所选均已在屏蔽名单 | 2.0s (DEFAULT) | `SelectionActionController.ets › blockSelected()` |

## 5. 歌单（10）

| Key | 中文（base） | 触发场景 | 时长 | 代码位置 |
|---|---|---|---|---|
| `playlist_has_no_songs` | 歌单还没有歌曲 | 空歌单/空二级页点击“播放全部” | 1.5s (SHORT) | `Index.ets › playDetailAll()` |
| `playlist_name_required` | 请输入歌单名称 | 新建/重命名歌单时名称为空 | 1.8s (NORMAL) | `PlaylistPickerController.ets › confirmCreatePlaylist()` |
| `playlist_name_exists` | 歌单名称为空或已存在 | 新建/重命名时名称重复 | 1.8s (NORMAL) | `PlaylistPickerController.ets › confirmCreatePlaylist()` |
| `renamed_playlist` | 已重命名为「%s」 | 重命名歌单成功 | 1.8s (NORMAL) | `PlaylistPickerController.ets › confirmCreatePlaylist()` |
| `created_playlist` | 已创建歌单「%s」 | 新建歌单成功 | 1.8s (NORMAL) | `PlaylistPickerController.ets › confirmCreatePlaylist()` |
| `added_song_count` | 已添加 %d 首歌曲 | 添加选中歌曲到歌单，实际新增若干 | 1.8s (NORMAL) | `PlaylistPickerController.ets › addSelectedToPlaylist()` |
| `songs_already_in_playlist` | 所选歌曲已在歌单中 | 添加选中歌曲但所选均已在歌单 | 1.8s (NORMAL) | `PlaylistPickerController.ets › addSelectedToPlaylist()` |
| `applied_changes` | 已%s | 选歌面板确认增删；从当前歌单移出选中歌曲 | 1.8s (NORMAL) | `PlaylistPickerController.confirmSongPicker()`；`Index.removeSelectedFromPlaylist()` |
| `applied_added` | 添加 %d 首 | `applied_changes` 的添加片段 | 1.8s（随 `applied_changes`） | `PlaylistPickerController.confirmSongPicker()` |
| `applied_removed` | 移出 %d 首 | `applied_changes` 的移出片段 | 1.8s（随 `applied_changes`） | `PlaylistPickerController.confirmSongPicker()` |

## 6. 导入（7）

| Key | 中文（base） | 触发场景 | 时长 | 代码位置 |
|---|---|---|---|---|
| `import_in_progress` | 正在导入，请稍候 | 导入进行中重复导入；添加文件夹、同步文件夹、导入面板再次触发 | 2.0s (DEFAULT) | `ImportController.importSongs()`；`MusicFolderRegistry.addMusicFolder()`；`MusicFolderSyncController.syncMusicFolder()/syncAllMusicFolders()`；`SheetHostView.ImportSheet` |
| `import_failed` | 导入失败，请重试 | 导入上下文缺失或导入失败 | 2.0s (DEFAULT) | `ImportController.importSongs()` / `notifyImport()` |
| `picker_open_failed` | 无法打开文件选择器，请重试 | 系统文件选择器打开失败（非用户取消） | 2.0s (DEFAULT) | `ImportController.importSongs()` |
| `imported_song_count` | 已导入 %d 首歌曲 | 导入成功并显示新增数量 | 2.0s (DEFAULT) | `ImportController.notifyImport()` |
| `import_duplicate_played` | 文件已在曲库中，正在播放 | 外部导入命中曲库已有文件并立即播放 | 2.0s (DEFAULT) | `ImportController.notifyImport()` |
| `import_no_new` | 已在歌曲列表中 | 导入完成但没有新增歌曲 | 2.0s (DEFAULT) | `ImportController.notifyImport()` |
| `import_timeout` | 导入超时，请重试 | 导入看门狗超时并强制复位 | 2.0s (DEFAULT) | `ImportController.startImportWatchdog()` → `notifyImport()` |

## 7. 歌词（8）

| Key | 中文（base） | 触发场景 | 时长 | 代码位置 |
|---|---|---|---|---|
| `lyrics_search_failed` | 网络搜索失败，请检查网络后重试 | 手动在线搜索歌词网络失败 | 2.0s (DEFAULT) | `LyricsController.ets › searchLyricsFromSource()` |
| `no_lyrics` | 暂无歌词 | 在线搜索歌词无结果 | 2.0s (DEFAULT) | `LyricsController.ets › searchLyricsFromSource()` |
| `lyrics_applied_online` | 已应用在线歌词 | 在线歌词应用成功 | 2.0s (DEFAULT) | `LyricsController.ets › searchLyricsFromSource()` |
| `lyrics_cleared` | 已清除歌词 | 清除当前/指定歌曲歌词 | 2.0s (DEFAULT) | `LyricsController.ets › clearLyricsForSong()` |
| `choose_lrc` | 请选择 .lrc 歌词文件 | 本地选择歌词时选到非 .lrc 文件 | 2.0s (DEFAULT) | `LyricsController.ets › pickLocalLyrics()` |
| `lyrics_read_failed` | 无法读取该歌词文件 | 读取 .lrc 文件失败 | 2.0s (DEFAULT) | `LyricsController.ets › pickLocalLyrics()` |
| `lyrics_applied` | 已应用本地歌词 | 本地歌词应用成功 | 2.0s (DEFAULT) | `LyricsController.ets › pickLocalLyrics()` |
| `lyrics_select_failed` | 选择歌词失败，请重试 | 本地歌词选择流程异常 | 2.0s (DEFAULT) | `LyricsController.ets › pickLocalLyrics()` |

## 8. 封面与复制（6）

| Key | 中文（base） | 触发场景 | 时长 | 代码位置 |
|---|---|---|---|---|
| `cover_refresh_success` | 封面已更新 | 歌曲信息页刷新封面成功 | 2.0s (DEFAULT) | `SongInfoSheet.ets › retryCover()` |
| `cover_refresh_failed` | 未找到封面 | 刷新封面未找到 | 2.0s (DEFAULT) | `SongInfoSheet.ets › retryCover()` |
| `song_title_copied` | 已复制歌名 | 长按歌名复制成功（歌曲操作面板） | 2.0s (DEFAULT) | `SongActionSheet.copyTitle()` → `Clipboard.copyPlainText()` |
| `song_title_copy_failed` | 复制歌名失败，请重试 | 复制歌名失败（歌曲操作面板） | 2.0s (DEFAULT) | `SongActionSheet.copyTitle()` → `Clipboard.copyPlainText()` |
| `song_info_copied` | 已复制歌名和歌手名 | 歌曲信息页复制按钮成功 | 2.0s (DEFAULT) | `SongInfoSheet.ets › copySongInfo()` → `Clipboard.copyPlainText()` |
| `song_info_copy_failed` | 复制歌名和歌手名失败，请重试 | 歌曲信息页复制按钮失败 | 2.0s (DEFAULT) | `SongInfoSheet.ets › copySongInfo()` → `Clipboard.copyPlainText()` |

## 9. 分享、另存为与投播（7）

| Key | 中文（base） | 触发场景 | 时长 | 代码位置 |
|---|---|---|---|---|
| `cast_failed` | 投播失败，请检查设备连接 | 投播选择器打开失败 | 2.0s (DEFAULT) | `PlayerViewModel.ets › openCastPicker()` |
| `share_unsupported` | 当前设备不支持系统分享 | 设备不支持系统分享 | 2.0s (DEFAULT) | `PlayerViewModel.ets › shareSong()` |
| `share_failed` | 分享失败，请重试 | 分享文件不存在或分享异常 | 2.0s (DEFAULT) | `PlayerViewModel.ets › shareSong()` |
| `save_as_unsupported` | 当前设备不支持保存文件 | 设备不支持另存为 | 2.0s (DEFAULT) | `PlayerViewModel.ets › saveSongAs()` |
| `save_as_done` | 已保存音乐文件和歌词 | 另存为成功，音频和歌词均保存 | 2.0s (DEFAULT) | `PlayerViewModel.ets › saveSongAs()` |
| `save_as_audio_only` | 音乐文件已保存，未找到歌词 | 另存为成功，仅保存音频 | 2.0s (DEFAULT) | `PlayerViewModel.ets › saveSongAs()` |
| `save_as_failed` | 保存失败 | 另存为文件不存在或保存异常 | 2.0s (DEFAULT) | `PlayerViewModel.ets › saveSongAs()` |

## 10. 文件夹同步（21）

| Key | 中文（base） | 触发场景 | 时长 | 代码位置 |
|---|---|---|---|---|
| `folder_select_failed` | 选择文件夹失败，请重试 | 添加上下文缺失或选择文件夹失败 | 2.0s (DEFAULT) | `MusicFolderRegistry.addMusicFolder()` |
| `folder_unsupported` | 当前设备不支持文件夹选择，请使用「导入文件」 | 设备不支持文件夹选择 | 2.5s / 2.0s | `MusicFolderRegistry.addMusicFolder()`；`SheetHostView.ImportSheet.onImportFolder` |
| `folder_overlap` | 该文件夹与已添加的文件夹重叠 | 选择的文件夹与已有文件夹重叠 | 2.0s (DEFAULT) | `MusicFolderRegistry.addMusicFolder()` |
| `choose_folder_first` | 请先选择音乐文件夹 | 单文件夹同步但 URI 为空 | 2.0s (DEFAULT) | `MusicFolderSyncController.syncMusicFolder()` |
| `no_music_folders` | 尚未添加可同步的音乐文件夹 | 同步全部但没有音乐文件夹 | 2.0s (DEFAULT) | `MusicFolderSyncController.syncAllMusicFolders()` |
| `scan_failed` | 扫描失败：%s | 文件夹扫描失败，`%s` 为错误信息 | 3.0s (ERROR) | `MusicFolderSyncController.syncMusicFolder()` |
| `sync_failed` | 同步音乐文件夹失败，请检查文件夹权限 | 同步全部时所有文件夹均失败 | 3.0s (ERROR) | `MusicFolderSyncController.syncAllMusicFolders()` |
| `sync_no_changes` | 没有需要同步的更改 | 同步完成但没有变化 | 2.0s (DEFAULT) | `MusicFolderSyncController.showSyncResultToast()` |
| `sync_summary` | 音乐库已同步：%s | 同步完成，显示各类变更汇总 | 2.5s (LONG) | `MusicFolderSyncController.showSyncResultToast()` |
| `sync_added` | 新增 %d 首 | `sync_summary` 的新增片段 | 2.5s（随 `sync_summary`） | `MusicFolderSyncController.showSyncResultToast()` |
| `sync_removed` | 移除 %d 首 | `sync_summary` 的移除片段 | 2.5s（随 `sync_summary`） | `MusicFolderSyncController.showSyncResultToast()` |
| `sync_updated` | 更新 %d 首 | `sync_summary` 的更新片段 | 2.5s（随 `sync_summary`） | `MusicFolderSyncController.showSyncResultToast()` |
| `sync_skipped` | 已存在 %d 首 | `sync_summary` 的已存在片段 | 2.5s（随 `sync_summary`） | `MusicFolderSyncController.showSyncResultToast()` |
| `sync_blocked` | 屏蔽 %d 首 | `sync_summary` 的屏蔽片段 | 2.5s（随 `sync_summary`） | `MusicFolderSyncController.showSyncResultToast()` |
| `sync_failed_count` | 失败 %d 首 | `sync_summary` 的失败片段 | 2.5s（随 `sync_summary`） | `MusicFolderSyncController.showSyncResultToast()` |
| `sync_lyrics` | 歌词 %d 首 | `sync_summary` 的歌词导入片段 | 2.5s（随 `sync_summary`） | `MusicFolderSyncController.showSyncResultToast()` |
| `sync_kept_folders` | %d 个文件夹扫描异常，已保留原歌曲 | `sync_summary` 的扫描异常保留片段 | 2.5s（随 `sync_summary`） | `MusicFolderSyncController.showSyncResultToast()` |
| `sync_failed_folders` | %d 个文件夹同步失败 | `sync_summary` 的文件夹失败片段 | 2.5s（随 `sync_summary`） | `MusicFolderSyncController.showSyncResultToast()` |
| `folder_sync_kept` | 扫描结果为空，已保留原有歌曲 | 单文件夹扫描为空，保留原歌曲 | 2.5s (LONG) | `MusicFolderSyncController.syncMusicFolder()` |
| `folder_sync_partial_kept` | 扫描结果异常，已保留原有歌曲 | 单文件夹扫描不足预期一半，保留原歌曲 | 2.5s (LONG) | `MusicFolderSyncController.syncMusicFolder()` |
| `folder_removed` | 已移除「%s」 | 设置页移除音乐文件夹成功 | 2.0s (DEFAULT) | `SettingsPage.removeFolder()` |

## 11. 账号与云同步（22）

| Key | 中文（base） | 触发场景 | 时长 | 代码位置 |
|---|---|---|---|---|
| `account_login_success` | 已登录华为账号 | 华为账号登录成功 | 2.0s (DEFAULT) | `SettingsPage.loginAccount()` |
| `account_login_failed` | 登录失败，请稍后重试 | 登录失败且无错误码 | 3.0s (ERROR) | `SettingsPage.loginAccount()` |
| `account_login_failed_code` | 登录失败（错误码 %s） | 登录失败并返回错误码 | 3.0s (ERROR) | `SettingsPage.loginAccount()` |
| `account_logged_out` | 已退出登录 | 退出登录成功 | 2.0s (DEFAULT) | `SettingsPage.logoutAccount()` |
| `cloud_sync_turned_off` | 云同步已关闭 | 关闭云同步；手动同步/强制上传时云同步未开启 | 2.0s (DEFAULT) | `SettingsPage.onCloudSyncToggle()` / `syncManually()` / `performForceUploadLocalData()` |
| `cloud_sync_no_data` | 暂无可同步的数据 | 云同步未初始化/无表；同步阶段无数据 | 2.0s (DEFAULT) | `SettingsPage.syncManually()` |
| `cloud_sync_partial` | 同步完成，部分数据未同步 | 手动同步成功但存在失败/剩余 | 2.5s (LONG) | `SettingsPage.buildSyncSuccessMessage()` → `syncManually()` |
| `cloud_sync_up_to_date` | 云端数据已是最新 | 手动同步成功且总数为 0 | 2.5s (LONG) | `SettingsPage.buildSyncSuccessMessage()` → `syncManually()` |
| `cloud_sync_complete` | 同步完成 | 手动同步成功且全部完成 | 2.5s (LONG) | `SettingsPage.buildSyncSuccessMessage()` → `syncManually()` |
| `cloud_sync_incomplete` | 同步未完成，请稍后重试 | 同步未完成、超时或失败；下拉刷新触发的后台同步失败 | 3.0s (ERROR) | `SettingsPage.syncManually()`；`CloudLibraryController.runPullRefresh()` |
| `cloud_sync_syncing` | 同步中… | 同步阶段为 SYNCING | 2.0s (DEFAULT) | `SettingsPage.syncManually()` |
| `cloud_sync_disabled` | 未开启云同步，请在设置—云空间中开启本应用的同步，或尝试手动关闭后再开启 | 云同步被系统关闭（code 3） | 2.5s (LONG) | `SettingsPage.syncManually()` |
| `cloud_sync_network_error` | 网络异常，同步未完成，请检查网络后重试 | 同步返回码 2（NETWORK_ERROR） | 2.5s (LONG) | `SettingsCloudController.syncFailureMessage()` |
| `cloud_sync_locked_by_others` | 另一台设备正在同步，请稍后重试 | 同步返回码 4（LOCKED_BY_OTHERS） | 2.5s (LONG) | `SettingsCloudController.syncFailureMessage()` |
| `cloud_sync_record_limit` | 同步数据量超过云端限制，请稍后重试 | 同步返回码 5（RECORD_LIMIT_EXCEEDED） | 2.5s (LONG) | `SettingsCloudController.syncFailureMessage()` |
| `cloud_sync_no_space` | 云空间不足，同步未完成，请清理云端空间后重试 | 同步返回码 6（NO_SPACE_FOR_ASSET） | 2.5s (LONG) | `SettingsCloudController.syncFailureMessage()` |
| `cloud_sync_network_policy` | 当前网络策略限制云同步，请切换网络后重试 | 同步返回码 7（BLOCKED_BY_NETWORK_STRATEGY） | 2.5s (LONG) | `SettingsCloudController.syncFailureMessage()` |
| `cloud_sync_timeout` | 同步超时，请稍后重试 | 完成回调超时（code -2） | 2.5s (LONG) | `SettingsCloudController.syncFailureMessage()` |
| `cloud_sync_failed_tables` | %s同步失败，请稍后重试 | 仅指定表同步失败（如 NAS 连接同步失败） | 2.5s (LONG) | `SettingsCloudController.syncFailureMessage()` |
| `cloud_sync_partial_failed_tables` | 其余数据已同步，%s同步失败，请稍后重试 | 部分表同步失败且其余表已同步 | 2.5s (LONG) | `SettingsCloudController.syncFailureMessage()` |
| `cloud_sync_failed_generic` | 同步失败，请稍后重试 | 同步失败但无具体表信息/非 0 返回码兜底 | 2.5s (LONG) | `SettingsCloudController.syncFailureMessage()` |
| `cloud_sync_force_done` | 已强制同步 | 强制上传成功 | 2.5s (LONG) | `SettingsPage.performForceUploadLocalData()` |
| `cloud_sync_force_empty` | 本机没有可同步的数据 | 强制上传时本机无可同步数据 | 2.0s (DEFAULT) | `SettingsPage.performForceUploadLocalData()` |
| `cloud_sync_force_failed` | 强制同步失败 | 强制上传失败 | 3.0s (ERROR) | `SettingsPage.performForceUploadLocalData()` |
| `cleared_cache` | 已清除 %s | 设置页清除缓存成功 | 2.0s (DEFAULT) | `SettingsPage.confirmClearCache()` 确认按钮 |

## 12. 云端音频管理（14）

| Key | 中文（base） | 触发场景 | 时长 | 代码位置 |
|---|---|---|---|---|
| `cloud_audio_upload_done` | 云端音频已更新 | 云端管理/曲库单曲/曲库多选上传成功 | 2.0s (DEFAULT) | `CloudAudioSheet.uploadSelected()`；`SongActionController.uploadCloud()`；`SelectionActionController.uploadCloud()` |
| `cloud_audio_wifi_required` | 已开启“仅 Wi-Fi 上传/下载”，当前不是 Wi-Fi，操作已取消 | 仅 Wi-Fi 模式下非 Wi-Fi 时上传/下载 | 2.0s / 3.0s | `CloudAudioController.canTransferCloudAudio()`；`CloudAudioSheet.uploadSelected()/downloadSelected()`；`SongActionController.uploadCloud()`；`SelectionActionController.uploadCloud()` |
| `cloud_audio_upload_no_local` | 选中歌曲没有可上传的本地文件 | 选中歌曲没有可上传本地文件 | 3.0s (ERROR) | `CloudAudioSheet.uploadSelected()`；`SongActionController.uploadCloud()`；`SelectionActionController.uploadCloud()` |
| `cloud_audio_not_logged_in` | 请先登录云账号 | 未登录云账号 | 3.0s (ERROR) | `CloudAudioSheet.uploadSelected()/downloadSelected()`；`SongActionController.uploadCloud()`；`SelectionActionController.uploadCloud()` |
| `cloud_audio_busy` | 正在处理，请稍后再试 | 云端传输占用 | 3.0s (ERROR) | `CloudAudioSheet.uploadSelected()/downloadSelected()`；`SongActionController.uploadCloud()`；`SelectionActionController.uploadCloud()` |
| `cloud_audio_upload_failed` | 上传失败，请稍后重试 | 上传失败 | 3.0s (ERROR) | `CloudAudioSheet.uploadSelected()`；`SongActionController.uploadCloud()`；`SelectionActionController.uploadCloud()` |
| `cloud_audio_download_done` | 云端音频已下载 | 云端音频下载成功 | 2.0s (DEFAULT) | `CloudAudioSheet.downloadSelected()` |
| `cloud_audio_download_no_cloud` | 选中歌曲没有可下载的云端音频 | 选中歌曲没有可下载云端音频 | 3.0s (ERROR) | `CloudAudioSheet.downloadSelected()` |
| `cloud_audio_download_failed` | 下载失败，请稍后重试 | 下载失败 | 3.0s (ERROR) | `CloudAudioSheet.downloadSelected()` |
| `cloud_audio_remove_done` | 云端音频已清理 | 云端音频清理成功 | 2.0s (DEFAULT) | `CloudAudioSheet.performRemoveSelected()` |
| `cloud_audio_remove_failed` | 没有可清理的云端音频 | 没有可清理的云端音频 | 3.0s (ERROR) | `CloudAudioSheet.performRemoveSelected()` |
| `cloud_song_downloading` | 正在下载 | 单首云端歌曲开始下载 | 2.0s (DEFAULT) | `CloudAudioController.performCloudDownload()` |
| `cloud_song_download_failed` | 下载失败，请稍后重试 | 单首云端歌曲下载失败或超时 | 3.0s (ERROR) | `CloudAudioController.performCloudDownload()` |
| `local_storage_full_download` | 本地空间不足，无法下载，请清理后重试 | 单曲/批量下载前或下载中发现本地空间不足 | 3.0s (ERROR) | `CloudAudioController.ensureCloudSongDownloaded()/downloadCloudAudioForSongs()`；`CloudAudioSheet.downloadSelected()` |

## 13. 动态文案与占位符

### 13.1 占位符与拼接

| Key | 动态规则 | 示例 |
|---|---|---|
| `applied_changes` | 模板为 `已%s`；`%s` 由 `applied_added` / `applied_removed` 用 `list_separator`（中文为“、”）拼接 | 已添加 2 首、移出 1 首 |
| `sync_summary` | 模板为 `音乐库已同步：%s`；`%s` 由 `sync_added`、`sync_removed`、`sync_updated`、`sync_skipped`、`sync_blocked`、`sync_failed_count`、`sync_lyrics`、`sync_kept_folders`、`sync_failed_folders` 用 `clause_separator`（中文为“，”）拼接 | 音乐库已同步：新增 2 首，移除 1 首，更新 3 首 |
| `scan_failed` | `%s` 为扫描错误信息；为空时回退 `folder_unreadable`（“无法读取文件夹”） | 扫描失败：无法读取文件夹 |
| `continue_song_missing` | `%s` 为歌曲标题；缺失标题走 `unknown_song` | 未找到《夜曲》 |
| `cleared_cache` | `%s` 为格式化后的缓存大小 | 已清除 12.3 MB |
| `folder_removed` | `%s` 为文件夹名称 | 已移除「Music」 |
| `renamed_playlist` | `%s` 为歌单名称 | 已重命名为「通勤」 |
| `created_playlist` | `%s` 为歌单名称 | 已创建歌单「通勤」 |
| `account_login_failed_code` | `%s` 为错误码；错误码 ≤ 0 时改用 `account_login_failed` | 登录失败（错误码 1001500001） |
| `missing_song_count` | 复数 key，`%d` 为移除数量 | 已移除 3 首文件缺失的歌曲 |
| `imported_song_count` | 复数 key，`%d` 为导入数量 | 已导入 5 首歌曲 |
| `added_song_count` | 复数 key，`%d` 为添加数量 | 已添加 2 首歌曲 |
| `favorited_count` | 复数 key，`%d` 为收藏数量 | 已收藏 3 首 |
| `blocked_count` | 复数 key，`%d` 为屏蔽数量 | 已屏蔽 3 首，可在设置中恢复 |

### 13.2 拼接片段说明

以下 key 只作为其他 Toast 的片段出现，不会单独弹出：

- `applied_added`、`applied_removed`：仅用于 `applied_changes`。
- `sync_added`、`sync_removed`、`sync_updated`、`sync_skipped`、`sync_blocked`、`sync_failed_count`、`sync_lyrics`、`sync_kept_folders`、`sync_failed_folders`：仅用于 `sync_summary`。
- `folder_unreadable`：仅作为 `scan_failed` 的 `%s` 回退片段。

分隔符：

- `list_separator`：中文为“、”。
- `clause_separator`：中文为“，”。

### 13.3 条件分支

- `playback_failed_skip`：播放失败且还能跳到下一首时显示；不能跳过时显示 `open_audio_failed` / `playback_failed` / `playback_error` 的原始消息。
- `buildSyncSuccessMessage`：`cloud_sync_partial` / `cloud_sync_up_to_date` / `cloud_sync_complete` 三选一。
- `sourceFilterToastKey`：`source_toast_all` / `source_toast_local` / `source_toast_cloud` 三选一。
- `playModeKey`：`mode_sequence` / `mode_single` / `mode_shuffle` / `mode_list` 四选一。
- `favorited_count` 与 `all_favorited`：按实际新增收藏数量回退。
- `blocked_count` 与 `all_blocked`：按实际新增屏蔽数量回退。
- `added_song_count` 与 `songs_already_in_playlist`：按实际新增歌单歌曲数量回退。

### 13.4 特殊重复 key

| Key | 多场景 / 多时长 |
|---|---|
| `already_blocked` | 单曲屏蔽流程 1.8s；导入命中已屏蔽 2.0s |
| `folder_unsupported` | `MusicFolderRegistry` 2.5s；`SheetHostView` 2.0s |
| `cloud_audio_wifi_required` | `CloudAudioController` 2.0s；`CloudAudioSheet` 3.0s |
| `import_in_progress` | 导入、文件夹注册、文件夹同步、导入面板均 2.0s |
| `favorites_cannot_delete` | 歌单页删除收藏、选择删除歌单均 1.5s |
| `cloud_sync_turned_off` | 关闭开关、手动同步、强制上传前检查均 2.0s |
| `cloud_sync_incomplete` | 手动同步失败分支共 3 处，均 3.0s |
| `cloud_sync_no_data` | 未初始化/无表、同步阶段无数据共 2 处，均 2.0s |
| `applied_changes` | 选歌面板确认、从歌单移除选中歌曲，均 1.8s |

## 14. 未纳入的提示文案

以下文案不属于 Toast，未列入本清单：

- 通知栏文案：导入通知、文件夹同步通知、云文件传输通知、NAS 传输通知。
- 弹窗文案：`AlertDialog`、`PromptAction.showDialog`、屏蔽确认、删除确认、强制同步确认、清除缓存确认等。
- 页面内文案：空状态、标签、按钮、无障碍描述、导入/同步进度标签。
- 仅用于通知标题或通知原因的 key：`sync_no_new_existing`、`sync_no_new_blocked`、`sync_no_new_failed`、`sync_no_new_updated`、`sync_no_new_removed`、`import_no_new_empty` 等。

## 15. 维护说明

- 新增 Toast 时，在调用处使用 `showAppToast` / `showToast` / `toast` 包装器，并补充 `I18n.t()` 或 `I18n.plural()` key。
- 修改文案时，以 `base/element/string.json`、`base/element/plural.json` 为准，并同步更新本文档。
- 新增或调整时长时，优先使用 `common/Timing.ets` 中的 `TOAST_*_MS` 常量。
- 本文档只列中文；英文资源维护在 `en_US/element/string.json`、`en_US/element/plural.json`。
- 代码位置使用“文件 › 方法/函数”简写，文件均位于 `entry/src/main/ets/`。
